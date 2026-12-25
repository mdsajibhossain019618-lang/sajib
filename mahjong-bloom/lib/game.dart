// Mahjong Bloom game orchestrator with modular UI screens (Step 2 UI/UX upgrade).
// Preserves all AdMob IDs/logic, Firebase events, FCM push, More Games and
// pure-Dart solvable board generation from lib/mahjong.dart.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'mahjong.dart';
import 'push.dart';
import 'ui/bloom_theme.dart';
import 'ui/bloom_widgets.dart';
import 'ui/home_view.dart';
import 'ui/how_to_view.dart';
import 'ui/more_games_view.dart';
import 'ui/settings_sheet.dart';

enum _Screen { splash, home, howTo, moreGames, playing }

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  bool _musicOn = true;
  bool _soundOn = true;
  bool _inForeground = true;
  bool _paused = false;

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
  final List<(int, int, int)> _history = []; // (tileA, tileB, pointsEarned)
  bool _ended = false;
  bool _won = false;
  String _loseReason = '';
  bool _secondChanceUsed = false;
  bool _adBusy = false;
  bool _noMovesDialogOpen = false;
  int _sessionEpoch = 0; // invalidates delayed match callbacks on reset/exit
  Timer? _timer;
  final List<({int id, String text, double x, double y})> _popups = [];
  int _popupSeq = 0;

  late final AnimationController _boardAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  late final AnimationController _shakeAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  int? _shakeId;
  late final AnimationController _pulseAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late final AnimationController _confettiAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PushService.instance.foregroundMessage.addListener(_onPush);
    _loadPrefs();
    Future.delayed(const Duration(milliseconds: 1700), () {
      if (mounted && _screen == _Screen.splash) {
        setState(() => _screen = _Screen.home);
      }
    });
  }

  void _syncPulseState() {
    final shouldPulse =
        _screen == _Screen.playing && (_selectedId != null || _hintIds.isNotEmpty);
    if (shouldPulse) {
      if (!_pulseAnim.isAnimating) _pulseAnim.repeat(reverse: true);
    } else if (_pulseAnim.isAnimating) {
      _pulseAnim.stop();
      _pulseAnim.value = 0;
    }
  }

  void _pauseAllAudio() {
    _music.pause();
    for (final p in _sfxPool) {
      p.pause();
    }
  }

  void _resumeMusicIfAllowed() {
    if (_musicOn && _inForeground && !_adBusy && !_paused) {
      _music.play();
    }
  }

  void _onPush() {
    final msg = PushService.instance.foregroundMessage.value;
    if (msg == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          pushToastText(
            title: msg.notification?.title,
            body: msg.notification?.body,
            data: msg.data,
          ),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _inForeground = true;
      _resumeMusicIfAllowed();
    } else {
      _inForeground = false;
      _pauseAllAudio();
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
    PushService.instance.updateProfile({
      'bestScore': _bestScore,
      'bestLevel': _bestLevel,
    });
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.32);
      _resumeMusicIfAllowed();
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
    if (!_soundOn || !_inForeground || _adBusy) return;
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
    if (_musicOn) {
      _resumeMusicIfAllowed();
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

  Future<void> _confirmResetProgress() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BloomColors.surfaceJade,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text(
          'Reset Progress?',
          style: TextStyle(color: BloomColors.ivory, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'This clears your saved best score and max level on this device.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: BloomColors.pink),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        _bestScore = 0;
        _bestLevel = 1;
        _selectedLevel = 1;
      });
      await _savePrefs();
      _toast('Progress reset.');
    }
  }

  // ---------------- game flow ----------------

  void _startLevel(int level) {
    final board = buildBoard(level);
    _timer?.cancel();
    _sessionEpoch++;
    setState(() {
      _screen = _Screen.playing;
      _paused = false;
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
      _noMovesDialogOpen = false;
      _popups.clear();
    });
    _syncPulseState();
    _resumeMusicIfAllowed();
    _boardAnim.forward(from: 0);
    _playSfx('levelup');
    Backend.instance.log('game_start', {'level': level});
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted ||
          _ended ||
          _paused ||
          _noMovesDialogOpen ||
          !_inForeground ||
          _adBusy) {
        return;
      }
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 5 && _secondsLeft > 0) _playSfx('click');
      if (_secondsLeft <= 0) _lose('Time up! The garden gate closed.');
    });
  }

  void _goHomeImmediate() {
    _sessionEpoch++;
    _timer?.cancel();
    setState(() {
      _screen = _Screen.home;
      _paused = false;
    });
    _syncPulseState();
    _resumeMusicIfAllowed();
  }

  Future<void> _confirmExitToHome() async {
    if (_ended) {
      _playSfx('click');
      _goHomeImmediate();
      return;
    }
    setState(() => _paused = true);
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BloomColors.surfaceJade,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          'Leave Level $_level?',
          style: TextStyle(color: BloomColors.ivory, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Your current board progress will be lost if you return Home.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Playing',
                style: TextStyle(color: BloomColors.gold)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: BloomColors.pink),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Home'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (leave == true) {
      _playSfx('click');
      _goHomeImmediate();
    } else {
      setState(() => _paused = false);
    }
  }

  void _togglePause() {
    if (_ended || _adBusy) return;
    _playSfx('click');
    setState(() => _paused = !_paused);
    if (_paused) {
      _pauseAllAudio();
    } else {
      _resumeMusicIfAllowed();
    }
  }

  void _lose(String reason) {
    if (_ended) return;
    _timer?.cancel();
    setState(() {
      _ended = true;
      _won = false;
      _paused = false;
      _loseReason = reason;
    });
    _syncPulseState();
    _playSfx('lose');
    Backend.instance.log(
      'game_end',
      {'level': _level, 'score': _score, 'result': 'lose'},
    );
  }

  void _win() {
    if (_ended) return;
    _timer?.cancel();
    final bonus = _secondsLeft * 10 + _hearts * 250;
    setState(() {
      _score += bonus;
      _ended = true;
      _won = true;
      _paused = false;
    });
    _syncPulseState();
    if (_score > _bestScore) _bestScore = _score;
    if (_level + 1 > _bestLevel) _bestLevel = _level + 1;
    _savePrefs();
    PushService.instance.updateProfile({
      'bestScore': _bestScore,
      'bestLevel': _bestLevel,
    });
    _confettiAnim.forward(from: 0);
    _playSfx('win');
    Backend.instance.log(
      'game_end',
      {'level': _level, 'score': _score, 'result': 'win'},
    );
    Backend.instance.log('level_up', {'level': _level + 1});
  }

  void _nextLevel() {
    _playSfx('click');
    final next = _level + 1;
    if (_level % 10 == 0) {
      setState(() => _adBusy = true);
      _pauseAllAudio();
      Ads.instance.showInterstitial(() {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _resumeMusicIfAllowed();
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
    if (_ended || _paused || _adBusy || tile.removed || _vanishing.isNotEmpty) {
      return;
    }
    if (!isFree(tile, _tiles)) {
      _shake(tile.id);
      _playSfx('wrong');
      _toast('Blocked tile — free tiles only!');
      return;
    }
    Tile? selected;
    if (_selectedId != null) {
      for (final t in _tiles) {
        if (t.id == _selectedId && !t.removed) {
          selected = t;
          break;
        }
      }
    }
    if (selected == null) {
      setState(() {
        _selectedId = tile.id;
        _hintIds = {};
      });
      _syncPulseState();
      _playSfx('select');
      return;
    }
    if (selected.id == tile.id) {
      setState(() => _selectedId = null);
      _syncPulseState();
      _playSfx('click');
      return;
    }
    if (selected.face == tile.face) {
      _matchPair(selected, tile);
    } else {
      setState(() {
        _selectedId = null;
        _combo = 0;
        _hearts--;
      });
      _syncPulseState();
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
    final epoch = _sessionEpoch;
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
    _syncPulseState();
    _playSfx('match');
    Future.delayed(const Duration(milliseconds: 360), () {
      if (!mounted || epoch != _sessionEpoch) return;
      final gained = comboScore(combo);
      setState(() {
        a.removed = true;
        b.removed = true;
        _vanishing = {};
        _history.add((a.id, b.id, gained));
        _pairsLeft--;
        _score += gained;
        _popups.add((
          id: _popupSeq++,
          text: combo > 1 ? '+$gained  x$combo' : '+$gained',
          x: (a.pos.x + b.pos.x) / 2,
          y: (a.pos.y + b.pos.y) / 2,
        ));
      });
      Future.delayed(const Duration(milliseconds: 850), () {
        if (mounted && epoch == _sessionEpoch) {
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
        backgroundColor: BloomColors.surfaceJade,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text(
          'No moves left',
          style: TextStyle(color: BloomColors.ivory, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'No free pair remains. Watch a short ad to shuffle remaining tiles (guaranteed solvable), or give up.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _noMovesDialogOpen = false;
              _lose('No moves left.');
            },
            child: const Text('Give up', style: TextStyle(color: BloomColors.roseGold)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: BloomColors.pink),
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
        backgroundColor: BloomColors.surfaceJade,
      ),
    );
  }

  void _powerUp(String kind) {
    if (_ended || _adBusy) return;
    if (kind == 'undo' && _history.isEmpty) {
      _toast('Nothing to undo yet.');
      return;
    }
    setState(() => _adBusy = true);
    _pauseAllAudio();
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _resumeMusicIfAllowed();
        Backend.instance.log('powerup', {'kind': kind, 'level': _level});
        switch (kind) {
          case 'hint':
            final pairs = availablePairs(_tiles);
            if (pairs.isEmpty) {
              _toast('No free pair — try Shuffle!');
            } else {
              setState(() => _hintIds = {pairs.first.$1.id, pairs.first.$2.id});
              _syncPulseState();
              _playSfx('hint');
            }
          case 'shuffle':
            setState(() {
              shuffleRemaining(_tiles, _spec?.faceKinds ?? 12, Random());
              _selectedId = null;
              _hintIds = {};
            });
            _syncPulseState();
            _boardAnim.forward(from: 0);
            _playSfx('shuffle');
            _toast('Shuffled — still solvable!');
          case 'undo':
            final (ai, bi, gained) = _history.removeLast();
            setState(() {
              _tiles[ai].removed = false;
              _tiles[bi].removed = false;
              _pairsLeft++;
              _score = max(0, _score - gained);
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
        _resumeMusicIfAllowed();
        _toast('Ad not ready — check internet and try again.');
      },
    );
  }

  void _secondChance() {
    if (_secondChanceUsed || _adBusy) return;
    setState(() => _adBusy = true);
    _pauseAllAudio();
    Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() {
          _adBusy = false;
          _secondChanceUsed = true;
          _ended = false;
          _paused = false;
          _hearts = max(_hearts, 2);
          _secondsLeft += 45;
        });
        _resumeMusicIfAllowed();
        _playSfx('levelup');
        _toast('Second chance! +45s, hearts restored.');
        Backend.instance.log('second_chance', {'level': _level});
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted ||
              _ended ||
              _paused ||
              _noMovesDialogOpen ||
              !_inForeground ||
              _adBusy) {
            return;
          }
          setState(() => _secondsLeft--);
          if (_secondsLeft <= 5 && _secondsLeft > 0) _playSfx('click');
          if (_secondsLeft <= 0) _lose('Time up! The garden gate closed.');
        });
        if (availablePairs(_tiles).isEmpty && _pairsLeft > 0) {
          _showNoMoves();
        }
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _resumeMusicIfAllowed();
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
          const Positioned.fill(child: GardenBackground()),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    child: switch (_screen) {
                      _Screen.splash => _splash(),
                      _Screen.home => HomeView(
                          key: const ValueKey('home'),
                          bestScore: _bestScore,
                          bestLevel: _bestLevel,
                          selectedLevel: _selectedLevel,
                          musicOn: _musicOn,
                          soundOn: _soundOn,
                          onLevelChanged: (lvl) {
                            setState(() => _selectedLevel = lvl);
                            _playSfx('click');
                          },
                          onPlay: () => _startLevel(_selectedLevel),
                          onOpenHowTo: () {
                            _playSfx('click');
                            setState(() => _screen = _Screen.howTo);
                          },
                          onOpenMoreGames: () {
                            _playSfx('click');
                            Backend.instance.log('more_games_open');
                            setState(() => _screen = _Screen.moreGames);
                          },
                          onOpenSettings: () {
                            _playSfx('click');
                            SettingsSheet.show(
                              context,
                              musicOn: _musicOn,
                              soundOn: _soundOn,
                              bestScore: _bestScore,
                              bestLevel: _bestLevel,
                              onToggleMusic: _toggleMusic,
                              onToggleSound: _toggleSound,
                              onResetProgress: _confirmResetProgress,
                            );
                          },
                          onToggleMusic: _toggleMusic,
                          onToggleSound: _toggleSound,
                        ),
                      _Screen.howTo => HowToView(
                          key: const ValueKey('howto'),
                          onBack: () {
                            _playSfx('click');
                            setState(() => _screen = _Screen.home);
                          },
                          onPlayNow: () => _startLevel(_selectedLevel),
                        ),
                      _Screen.moreGames => MoreGamesView(
                          key: const ValueKey('moregames'),
                          onBack: () {
                            _playSfx('click');
                            setState(() => _screen = _Screen.home);
                          },
                          onTapGame: (game) async {
                            _playSfx('click');
                            Backend.instance.log('more_game_tap', {
                              'game': game.name,
                              'package': game.packageId,
                            });
                            final uri = Uri.parse(game.storeUrl);
                            try {
                              await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                            } catch (_) {
                              _toast('Could not open the store link.');
                            }
                          },
                        ),
                      _Screen.playing => _gameScreen(),
                    },
                  ),
                ),
                // Fixed reserved banner space (never overlaps gameplay buttons).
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
                    CircularProgressIndicator(color: BloomColors.gold),
                    SizedBox(height: 14),
                    Text(
                      'Loading ad…',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _splash() {
    return Center(
      key: const ValueKey('splash'),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeOutBack,
        builder: (_, v, child) => Opacity(
          opacity: v.clamp(0, 1),
          child: Transform.scale(scale: 0.74 + 0.26 * v, child: child),
        ),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BloomLogo(size: 168),
            SizedBox(height: 22),
            BloomTitle(fontSize: 38),
            SizedBox(height: 8),
            Text(
              'Match the garden tiles',
              style: TextStyle(color: Colors.white70, fontSize: 15),
            ),
            SizedBox(height: 26),
            SizedBox(
              width: 132,
              child: LinearProgressIndicator(
                color: BloomColors.gold,
                backgroundColor: Colors.white24,
                minHeight: 5,
              ),
            ),
          ],
        ),
      ),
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
      key: const ValueKey('playing'),
      children: [
        Column(
          children: [
            // Top HUD Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _confirmExitToHome,
                    tooltip: 'Home',
                    icon: const Icon(Icons.home_rounded, color: Colors.white),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withOpacity(0.14),
                      minimumSize: const Size(40, 40),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: _togglePause,
                    tooltip: 'Pause',
                    icon: Icon(
                      _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                      color: Colors.white,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withOpacity(0.14),
                      minimumSize: const Size(40, 40),
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatChip(icon: Icons.flag_rounded, text: 'Lv $_level', compact: true),
                  const Spacer(),
                  StatChip(icon: Icons.star_rounded, text: '$_score', compact: true),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 3; i++)
                        Icon(
                          i < _hearts
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: i < _hearts ? BloomColors.pink : Colors.white38,
                          size: 21,
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // Timer & Progress Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  Icon(
                    Icons.timer_rounded,
                    color: _secondsLeft <= 30
                        ? BloomColors.danger
                        : BloomColors.gold,
                    size: 19,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '$mm:$ss',
                    style: TextStyle(
                      color: _secondsLeft <= 30
                          ? BloomColors.danger
                          : Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(BloomRadii.pill),
                      child: LinearProgressIndicator(
                        value: timeFrac,
                        minHeight: 8,
                        color: _secondsLeft <= 30
                            ? BloomColors.danger
                            : BloomColors.gold,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '$_pairsLeft left',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                  if (_combo > 1) ...[
                    const SizedBox(width: 8),
                    StatChip(
                      icon: Icons.local_fire_department_rounded,
                      text: 'x$_combo',
                      accent: BloomColors.amber,
                      compact: true,
                    ),
                  ],
                ],
              ),
            ),

            // Responsive, Clipped Game Board (prevents accidental ad overlap)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: ClipRect(
                  child: RepaintBoundary(
                    child: Center(child: _board(spec)),
                  ),
                ),
              ),
            ),

            // Power-up Dock (clearly separated from banner ad below)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.22),
                border: Border(
                  top: BorderSide(color: Colors.white.withOpacity(0.1)),
                ),
              ),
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
        if (_paused && !_ended) _pauseOverlay(),
        if (_ended) _endOverlay(),
      ],
    );
  }

  Widget _powerBtn(IconData icon, String label, String kind) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _powerUp(kind),
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          width: 74,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            gradient: BloomColors.jadeButtonGradient,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withOpacity(0.38)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.28),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: BloomColors.gold, size: 22),
              const SizedBox(height: 2),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              const Text(
                '▶ ad',
                style: TextStyle(color: Colors.white60, fontSize: 9.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _board(LevelSpec spec) {
    // Compute free-tile lookup once per rebuild instead of O(N^2) inside every tile.
    final freeIds = <int>{};
    for (final t in _tiles) {
      if (!t.removed && isFree(t, _tiles)) {
        freeIds.add(t.id);
      }
    }
    final sorted = [..._tiles]..sort((a, b) {
        final byZ = a.pos.z.compareTo(b.pos.z);
        return byZ != 0 ? byZ : a.pos.y.compareTo(b.pos.y);
      });

    return LayoutBuilder(
      builder: (context, constraints) {
        const aspect = 1.24;
        const padX = 16.0;
        const padY = 22.0;
        final maxW = max(1.0, (constraints.maxWidth - padX) / spec.cols);
        final maxH = max(1.0, ((constraints.maxHeight - padY) / spec.rows) / aspect);
        final tileW = min(maxW, maxH).clamp(24.0, 68.0);
        final tileH = tileW * aspect;
        final boardW = tileW * spec.cols + padX;
        final boardH = tileH * spec.rows + padY;

        return SizedBox(
          width: boardW,
          height: boardH,
          child: AnimatedBuilder(
            animation: Listenable.merge([_boardAnim, _shakeAnim, _pulseAnim]),
            builder: (context, _) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final tile in sorted)
                    if (!tile.removed)
                      _tileWidget(tile, tileW, tileH, freeIds.contains(tile.id)),
                  for (final p in _popups)
                    Positioned(
                      left: 8 + p.x * tileW - 36,
                      top: 8 + p.y * tileH - 14,
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey('popup-${p.id}'),
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 850),
                        builder: (_, v, child) => Opacity(
                          opacity: (1 - v).clamp(0, 1),
                          child: Transform.translate(
                            offset: Offset(0, -32 * v),
                            child: child,
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [BloomColors.gold, BloomColors.pink],
                            ),
                            borderRadius: BorderRadius.circular(BloomRadii.pill),
                          ),
                          child: Text(
                            p.text,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 13.5,
                            ),
                          ),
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

  Widget _tileWidget(Tile tile, double tileW, double tileH, bool free) {
    final selected = tile.id == _selectedId;
    final hinted = _hintIds.contains(tile.id);
    final vanishing = _vanishing.contains(tile.id);
    final delay = (tile.id % 24) / 24 * 0.4;
    final enter = ((_boardAnim.value - delay) / (1 - delay)).clamp(0.0, 1.0);
    final enterScale = Curves.easeOutBack.transform(enter);
    final shakeOffset = tile.id == _shakeId
        ? sin(_shakeAnim.value * pi * 5) * 5 * (1 - _shakeAnim.value)
        : 0.0;
    final faceColor =
        BloomColors.faceAccents[tile.face % BloomColors.faceAccents.length];
    final left = 8 + tile.pos.x * tileW + tile.pos.z * 2.4 + shakeOffset;
    final top = 12 + tile.pos.y * tileH - tile.pos.z * 4.2;

    final face = Stack(
      children: [
        // 3D Jade side depth
        Positioned.fill(
          child: Transform.translate(
            offset: const Offset(2.5, 3.5),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [BloomColors.tileEdgeTop, BloomColors.tileEdgeBottom],
                ),
                borderRadius: BorderRadius.circular(tileW * 0.2),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Container(
            margin: const EdgeInsets.only(right: 2.5, bottom: 3.5),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: selected || hinted
                    ? const [Color(0xFFFFF3D6), Color(0xFFFFE3EC)]
                    : const [Colors.white, BloomColors.ivory],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(tileW * 0.2),
              border: Border.all(
                color: selected
                    ? BloomColors.pink
                    : hinted
                        ? BloomColors.gold
                        : BloomColors.roseGold.withOpacity(0.75),
                width: selected || hinted ? 2.6 : 1.4,
              ),
              boxShadow: [
                if (selected || hinted)
                  BoxShadow(
                    color: (selected ? BloomColors.pink : BloomColors.gold)
                        .withOpacity(0.45 + 0.35 * _pulseAnim.value),
                    blurRadius: 14,
                    spreadRadius: 1,
                  ),
                BoxShadow(
                  color: Colors.black.withOpacity(0.24),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Stack(
              children: [
                Center(
                  child: Text(
                    kFaces[tile.face % kFaces.length],
                    style: TextStyle(fontSize: tileW * 0.58),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 2.5,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < (tile.face % 3) + 1; i++)
                        Container(
                          width: max(3.5, tileW * 0.095),
                          height: max(3.5, tileW * 0.095),
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: faceColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ),
                if (!free)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: BloomColors.blockedMask.withOpacity(0.46),
                        borderRadius: BorderRadius.circular(tileW * 0.18),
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
          duration: const Duration(milliseconds: 340),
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

  Widget _pauseOverlay() {
    return Container(
      color: Colors.black54,
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 32),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0E6B54), Color(0xFF083F36)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(BloomRadii.xl),
            border: Border.all(
              color: BloomColors.gold.withOpacity(0.55),
              width: 1.8,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.pause_circle_filled_rounded,
                color: BloomColors.gold,
                size: 56,
              ),
              const SizedBox(height: 8),
              Text(
                'Paused · Level $_level',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 18),
              GlossyButton(
                label: 'Resume',
                icon: Icons.play_arrow_rounded,
                expand: true,
                onTap: _togglePause,
              ),
              const SizedBox(height: 10),
              GlossyButton(
                label: 'Restart Level',
                icon: Icons.refresh_rounded,
                colors: const [BloomColors.jadeLight, BloomColors.jade],
                fontSize: 17,
                expand: true,
                onTap: () => _startLevel(_level),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _goHomeImmediate,
                child: const Text(
                  'Return Home',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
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
      color: Colors.black.withOpacity(0.58),
      child: Stack(
        children: [
          if (_won)
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _confettiAnim,
                builder: (_, __) => CustomPaint(
                  painter: ConfettiPainter(_confettiAnim.value),
                ),
              ),
            ),
          Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutBack,
              builder: (_, v, child) => Transform.scale(
                scale: 0.78 + 0.22 * v.clamp(0, 1),
                child: Opacity(opacity: v.clamp(0, 1), child: child),
              ),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0E6B54), Color(0xFF083F36)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(BloomRadii.xl),
                  border: Border.all(
                    color: BloomColors.gold.withOpacity(0.65),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.45),
                      blurRadius: 28,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_won ? '🌸' : '🌧️', style: const TextStyle(fontSize: 54)),
                    const SizedBox(height: 6),
                    Text(
                      _won ? 'Level $_level Bloomed!' : 'Level $_level Wilted',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (_won) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < 3; i++)
                            Icon(
                              i < stars
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: i < stars ? BloomColors.gold : Colors.white38,
                              size: 42,
                            ),
                        ],
                      ),
                    ] else ...[
                      const SizedBox(height: 8),
                      Text(
                        _loseReason,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    StatChip(icon: Icons.star_rounded, text: 'Score $_score'),
                    const SizedBox(height: 18),
                    if (!_won && !_secondChanceUsed) ...[
                      GlossyButton(
                        label: 'Second Chance (ad)',
                        icon: Icons.replay_circle_filled_rounded,
                        fontSize: 16,
                        expand: true,
                        colors: const [Color(0xFFFFB300), Color(0xFFFF7A59)],
                        onTap: _secondChance,
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: GlossyButton(
                            label: _won ? 'Next' : 'Retry',
                            icon: _won
                                ? Icons.arrow_forward_rounded
                                : Icons.refresh_rounded,
                            fontSize: 17,
                            expand: true,
                            onTap: _won ? _nextLevel : () => _startLevel(_level),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GlossyButton(
                            label: 'Home',
                            icon: Icons.home_rounded,
                            fontSize: 17,
                            expand: true,
                            colors: const [BloomColors.jadeLight, BloomColors.jade],
                            onTap: _goHomeImmediate,
                          ),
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
