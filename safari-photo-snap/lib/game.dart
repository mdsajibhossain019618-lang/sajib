// Safari Photo Snap: premium savanna photo-hunt. Splash -> home ->
// how-to -> level map -> game -> win/lose, More Games page, separate
// Music/Sound toggles, backgrounding stops all audio.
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
import 'safari.dart';

enum _Screen { splash, home, howTo, levels, playing, moreGames }

const _ink = Color(0xFF3A1E05);
const _cream = Color(0xFFFFF3DC);
const _gold = Color(0xFFFFB703);
const _sunset = Color(0xFFFB8500);
const _leaf = Color(0xFF2E7D32);

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> with WidgetsBindingObserver {
  _Screen _screen = _Screen.splash;
  SharedPreferences? _prefs;
  bool _musicOn = true;
  bool _soundOn = true;
  bool _inForeground = true;
  bool _musicReady = false;
  final AudioPlayer _music = AudioPlayer();
  final List<AudioPlayer> _sfxPool = List.generate(4, (_) => AudioPlayer());
  int _sfxAt = 0;

  int _unlocked = 1;
  int _coins = 0;
  Map<int, int> _stars = {};

  SafariLevel? _lvl;
  final Set<int> _snapped = {};
  final Set<int> _missed = {};
  Map<int, int> _found = {};
  int _filmLeft = 0;
  int _score = 0;
  bool _ended = false;
  bool _won = false;
  bool _paused = false;
  bool _secondChanceUsed = false;
  bool _adBusy = false;
  int? _hintTile;
  int? _flashTile;
  int? _shakeTile;
  Timer? _idleTimer;
  String? _toastMsg;
  Timer? _toastTimer;

  List<MoreGame> _moreGames = kMoreGames;
  bool _moreGamesLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  Future<void> _boot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      _unlocked = prefs.getInt('unlocked') ?? 1;
      _coins = prefs.getInt('coins') ?? 0;
      _musicOn = prefs.getBool('music') ?? true;
      _soundOn = prefs.getBool('sound') ?? true;
      final raw = prefs.getString('stars');
      if (raw != null) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        _stars = map.map((k, v) => MapEntry(int.parse(k), v as int));
      }
    } catch (_) {}
    unawaited(_startMusic());
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (mounted && _screen == _Screen.splash) {
      setState(() => _screen = _Screen.home);
    }
  }

  Future<void> _startMusic() async {
    try {
      await _music.setAsset('assets/audio/music.wav');
      await _music.setLoopMode(LoopMode.one);
      await _music.setVolume(0.32);
      _musicReady = true;
      if (_musicOn && _inForeground) await _music.play();
    } catch (_) {}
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
    WidgetsBinding.instance.removeObserver(this);
    _idleTimer?.cancel();
    _toastTimer?.cancel();
    _music.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    super.dispose();
  }

  void _playSfx(String name) {
    if (!_soundOn || !_inForeground) return;
    final player = _sfxPool[_sfxAt++ % _sfxPool.length];
    unawaited(() async {
      try {
        await player.setAsset('assets/audio/$name.wav');
        await player.setVolume(0.85);
        await player.play();
      } catch (_) {}
    }());
  }

  void _savePrefs() {
    final prefs = _prefs;
    if (prefs == null) return;
    prefs.setInt('unlocked', _unlocked);
    prefs.setInt('coins', _coins);
    prefs.setBool('music', _musicOn);
    prefs.setBool('sound', _soundOn);
    prefs.setString(
        'stars', jsonEncode(_stars.map((k, v) => MapEntry('$k', v))));
  }

  void _toggleMusic() {
    setState(() => _musicOn = !_musicOn);
    if (_musicOn && _inForeground && _musicReady) {
      _music.play().catchError((_) {});
    } else {
      _music.pause().catchError((_) {});
    }
    _savePrefs();
    _playSfx('click');
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    if (!_soundOn) {
      for (final p in _sfxPool) {
        p.pause().catchError((_) {});
      }
    }
    _savePrefs();
    if (_soundOn) _playSfx('click');
  }

  void _toast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastMsg = msg);
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _toastMsg = null);
    });
  }

  // ---------------- gameplay ----------------

  void _startLevel(int level) {
    final lvl = generateLevel(level);
    setState(() {
      _lvl = lvl;
      _snapped.clear();
      _missed.clear();
      _found = {for (final k in lvl.targets.keys) k: 0};
      _filmLeft = lvl.film;
      _score = 0;
      _ended = false;
      _won = false;
      _paused = false;
      _secondChanceUsed = false;
      _hintTile = null;
      _flashTile = null;
      _shakeTile = null;
      _screen = _Screen.playing;
    });
    _playSfx('select');
    Backend.instance.log('game_start', {'level': level});
    _armIdleHint();
  }

  void _armIdleHint() {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted || _ended || _screen != _Screen.playing) return;
      final tile = _firstUnsnappedTarget();
      if (tile != null) setState(() => _hintTile = tile);
    });
  }

  int? _firstUnsnappedTarget() {
    final lvl = _lvl;
    if (lvl == null) return null;
    for (var i = 0; i < lvl.tiles.length; i++) {
      if (!_snapped.contains(i) &&
          (_found[lvl.tiles[i]] ?? 0) < (lvl.targets[lvl.tiles[i]] ?? 0)) {
        return i;
      }
    }
    return null;
  }

  void _tapTile(int i) {
    final lvl = _lvl;
    if (lvl == null || _ended || _paused || _adBusy) return;
    if (_snapped.contains(i) || _missed.contains(i)) return;
    final animal = lvl.tiles[i];
    final need = lvl.targets[animal] ?? 0;
    final have = _found[animal] ?? 0;
    _playSfx('snap');
    setState(() {
      _flashTile = i;
      _hintTile = null;
      _filmLeft--;
    });
    Timer(const Duration(milliseconds: 260), () {
      if (mounted) setState(() => _flashTile = null);
    });
    if (need > have) {
      setState(() {
        _snapped.add(i);
        _found[animal] = have + 1;
        _score += 100 + _filmLeft * 5;
      });
      _playSfx('good');
      if (_found.values.fold(0, (a, b) => a + b) >= lvl.targetTotal) {
        _win();
        return;
      }
    } else {
      setState(() {
        _missed.add(i);
        _shakeTile = i;
      });
      _playSfx('wrong');
      Timer(const Duration(milliseconds: 350), () {
        if (mounted) setState(() => _shakeTile = null);
      });
      if (_filmLeft <= 0) {
        _lose();
        return;
      }
    }
    _armIdleHint();
  }

  void _win() {
    final lvl = _lvl!;
    final spare = lvl.film - lvl.targetTotal;
    final stars = starsFor(filmLeft: _filmLeft, spare: spare);
    final earned = 20 + stars * 10 + lvl.level;
    setState(() {
      _ended = true;
      _won = true;
      _coins += earned;
      if ((_stars[lvl.level] ?? 0) < stars) _stars[lvl.level] = stars;
      if (_unlocked < lvl.level + 1) _unlocked = lvl.level + 1;
    });
    _savePrefs();
    _playSfx('win');
    Timer(const Duration(milliseconds: 500), () => _playSfx('coin'));
    Backend.instance.log('level_up', {'level': lvl.level, 'score': _score});
    Backend.instance
        .log('game_end', {'level': lvl.level, 'won': true, 'score': _score});
  }

  void _lose() {
    setState(() {
      _ended = true;
      _won = false;
    });
    _playSfx('lose');
    Backend.instance.log(
        'game_end', {'level': _lvl!.level, 'won': false, 'score': _score});
  }

  void _nextLevel() {
    final next = _lvl!.level + 1;
    _playSfx('click');
    if (next % 10 == 0) {
      Ads.instance.showInterstitial(() {
        if (mounted) _startLevel(next);
      });
    } else {
      _startLevel(next);
    }
  }

  Future<void> _rewarded(VoidCallback reward) async {
    if (_adBusy) return;
    setState(() => _adBusy = true);
    _playSfx('click');
    await Ads.instance.showRewarded(
      onReward: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        reward();
      },
      onUnavailable: () {
        if (!mounted) return;
        setState(() => _adBusy = false);
        _toast('Ad not ready yet. Try again in a moment.');
      },
    );
    if (mounted && _adBusy) setState(() => _adBusy = false);
  }

  void _hintPowerUp() {
    _rewarded(() {
      final tile = _firstUnsnappedTarget();
      if (tile != null) {
        setState(() => _hintTile = tile);
        _playSfx('hint');
        _toast('Hint: snap the glowing animal!');
      }
    });
  }

  void _extraFilm() {
    _rewarded(() {
      setState(() => _filmLeft += 3);
      _playSfx('levelup');
      _toast('+3 film shots!');
    });
  }

  void _secondChance() {
    _rewarded(() {
      setState(() {
        _filmLeft += 5;
        _secondChanceUsed = true;
        _ended = false;
        _won = false;
      });
      _playSfx('levelup');
      _toast('Second chance: +5 film! Keep snapping!');
      _armIdleHint();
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
    try {
      final ok = await launchUrl(Uri.parse(game.storeUrl),
          mode: LaunchMode.externalApplication);
      if (!ok && mounted) _toast('Could not open Play Store.');
    } catch (_) {
      if (mounted) _toast('Could not open Play Store.');
    }
  }

  void _goHome() {
    _idleTimer?.cancel();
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
    } else if (_screen == _Screen.playing && !_ended) {
      setState(() => _paused = true);
    } else if (_screen != _Screen.home && _screen != _Screen.splash) {
      setState(() => _screen = _Screen.home);
    }
  }

  // ---------------- shared widgets ----------------

  Widget _pill(IconData icon, String text, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.35),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withOpacity(0.35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: color ?? _gold),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 15)),
      ]),
    );
  }

  Widget _bigButton(String label, IconData icon, VoidCallback onTap,
      {List<Color> colors = const [_gold, _sunset], double fontSize = 22}) {
    return _PressScale(
      onTap: onTap,
      child: Container(
        height: 60,
        padding: const EdgeInsets.symmetric(horizontal: 28),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
                color: colors.last.withOpacity(0.55),
                blurRadius: 18,
                offset: const Offset(0, 8)),
          ],
          border: Border.all(color: Colors.white.withOpacity(0.65), width: 2),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: _ink, size: 28),
          const SizedBox(width: 10),
          Text(label,
              style: TextStyle(
                  color: _ink,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4)),
        ]),
      ),
    );
  }

  Widget _menuButton(String label, IconData icon, VoidCallback onTap) {
    return _PressScale(
      onTap: onTap,
      child: Container(
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: _cream.withOpacity(0.94),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.25),
                blurRadius: 10,
                offset: const Offset(0, 5)),
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: _sunset, size: 24),
          const SizedBox(width: 8),
          Text(label,
              style: const TextStyle(
                  color: _ink, fontSize: 17, fontWeight: FontWeight.w800)),
        ]),
      ),
    );
  }

  Widget _toggleRow(String label, IconData icon, bool on, VoidCallback tap) {
    return _PressScale(
      onTap: tap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.35),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withOpacity(0.35)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: on ? _gold : Colors.white54, size: 22),
          const SizedBox(width: 7),
          Text(label,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15)),
          const SizedBox(width: 7),
          Icon(on ? Icons.toggle_on : Icons.toggle_off,
              color: on ? _gold : Colors.white54, size: 30),
        ]),
      ),
    );
  }

  Widget _title(String text, double size) {
    return Text(text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          color: _cream,
          letterSpacing: 0.5,
          shadows: const [
            Shadow(color: Color(0x99000000), blurRadius: 12, offset: Offset(0, 4)),
          ],
        ));
  }

  // ---------------- screens ----------------

  Widget _splashScreen() {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.elasticOut,
          builder: (_, scale, child) =>
              Transform.scale(scale: scale, child: child),
          child: Container(
            width: 190,
            height: 190,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(44),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(0.45),
                    blurRadius: 30,
                    offset: const Offset(0, 14)),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(44),
              child: Image.asset('assets/logo.png', fit: BoxFit.cover),
            ),
          ),
        ),
        const SizedBox(height: 26),
        _title('Safari Photo Snap', 34),
        const SizedBox(height: 8),
        const Text('📸 Snap the wild animals!',
            style: TextStyle(
                color: _cream, fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 30),
        const SizedBox(
          width: 34,
          height: 34,
          child: CircularProgressIndicator(color: _gold, strokeWidth: 4),
        ),
      ]),
    );
  }

  Widget _homeScreen() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Row(children: [
          _pill(Icons.monetization_on_rounded, '$_coins'),
          const Spacer(),
          _pill(Icons.photo_camera_rounded, 'Level $_unlocked'),
        ]),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(children: [
            const SizedBox(height: 18),
            Container(
              width: 168,
              height: 168,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(40),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withOpacity(0.45),
                      blurRadius: 28,
                      offset: const Offset(0, 12)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(40),
                child: Image.asset('assets/logo.png', fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 18),
            _title('Safari\nPhoto Snap', 40),
            const SizedBox(height: 8),
            const Text('Find the animals. Snap them all!',
                style: TextStyle(
                    color: _cream,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 26),
            _bigButton('PLAY', Icons.photo_camera_rounded,
                () => _startLevel(_unlocked),
                fontSize: 26),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                _menuButton('Levels', Icons.map_rounded, () {
                  _playSfx('click');
                  setState(() => _screen = _Screen.levels);
                }),
                _menuButton('How to Play', Icons.help_rounded, () {
                  _playSfx('click');
                  setState(() => _screen = _Screen.howTo);
                }),
                _menuButton('More Games', Icons.sports_esports_rounded,
                    _openMoreGames),
              ],
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                _toggleRow('Music', Icons.music_note_rounded, _musicOn,
                    _toggleMusic),
                _toggleRow('Sound', Icons.volume_up_rounded, _soundOn,
                    _toggleSound),
              ],
            ),
            const SizedBox(height: 18),
          ]),
        ),
      ),
      const BannerAdBox(),
    ]);
  }

  Widget _howToScreen() {
    Widget step(String emoji, String title, String body) {
      return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _cream.withOpacity(0.96),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.25),
                blurRadius: 12,
                offset: const Offset(0, 6)),
          ],
        ),
        child: Row(children: [
          Text(emoji, style: const TextStyle(fontSize: 40)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: _ink,
                          fontSize: 19,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Text(body,
                      style: const TextStyle(
                          color: Color(0xFF6B4A26),
                          fontSize: 15,
                          fontWeight: FontWeight.w600)),
                ]),
          ),
        ]),
      );
    }

    return Column(children: [
      _topBar('How to Play'),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(children: [
            step('🎯', 'Check your photo list',
                'The card on top shows which animals to snap, and how many of each.'),
            step('📸', 'Tap an animal to snap it',
                'Tap a matching animal and it goes into your photo album with a flash.'),
            step('🎞️', 'Watch your film!',
                'Every tap uses 1 film shot. Wrong animals waste film — snap all targets before it runs out.'),
            step('⭐', 'Win stars and coins',
                'Finish with film to spare for 3 stars. Stuck? Watch an ad for a hint or extra film.'),
            const SizedBox(height: 8),
            _bigButton('START SNAPPING', Icons.photo_camera_rounded,
                () => _startLevel(_unlocked)),
          ]),
        ),
      ),
      const BannerAdBox(),
    ]);
  }

  Widget _topBar(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 16, 6),
      child: Row(children: [
        _PressScale(
          onTap: _goHome,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.35),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withOpacity(0.35)),
            ),
            child: const Icon(Icons.arrow_back_rounded,
                color: Colors.white, size: 26),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: _title(title, 26)),
        _pill(Icons.monetization_on_rounded, '$_coins'),
      ]),
    );
  }

  Widget _levelsScreen() {
    final count = max(60, _unlocked + 20);
    return Column(children: [
      _topBar('Safari Levels'),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
          ),
          itemCount: count,
          itemBuilder: (_, i) {
            final level = i + 1;
            final locked = level > _unlocked;
            final stars = _stars[level] ?? 0;
            return _PressScale(
              onTap: locked
                  ? () {
                      _playSfx('wrong');
                      _toast('Finish level ${level - 1} first!');
                    }
                  : () => _startLevel(level),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: locked
                        ? const [Color(0xFF8D7B68), Color(0xFF5D4A36)]
                        : const [_gold, _sunset],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: Colors.white.withOpacity(0.55), width: 2),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 4)),
                  ],
                ),
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (locked)
                        const Icon(Icons.lock_rounded,
                            color: Colors.white70, size: 26)
                      else
                        Text('$level',
                            style: const TextStyle(
                                color: _ink,
                                fontSize: 24,
                                fontWeight: FontWeight.w900)),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var s = 0; s < 3; s++)
                            Icon(Icons.star_rounded,
                                size: 15,
                                color: s < stars
                                    ? const Color(0xFF7A3E00)
                                    : Colors.white.withOpacity(0.45)),
                        ],
                      ),
                    ]),
              ),
            );
          },
        ),
      ),
      const BannerAdBox(),
    ]);
  }

  Widget _playingScreen() {
    final lvl = _lvl!;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Row(children: [
          _PressScale(
            onTap: () {
              _playSfx('click');
              setState(() => _paused = true);
            },
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.35),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withOpacity(0.35)),
              ),
              child: const Icon(Icons.pause_rounded,
                  color: Colors.white, size: 26),
            ),
          ),
          const SizedBox(width: 10),
          _pill(Icons.photo_camera_rounded, 'Level ${lvl.level}'),
          const Spacer(),
          _pill(Icons.stars_rounded, '$_score'),
          const SizedBox(width: 8),
          _pill(Icons.camera_roll_rounded, '$_filmLeft',
              color: _filmLeft <= 3 ? const Color(0xFFFF6B6B) : _gold),
        ]),
      ),
      // Photo list card.
      Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: _cream.withOpacity(0.97),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 12,
                offset: const Offset(0, 6)),
          ],
        ),
        child: Row(children: [
          const Text('📋', style: TextStyle(fontSize: 26)),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(spacing: 14, runSpacing: 6, children: [
              for (final e in lvl.targets.entries)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(kAnimals[e.key].emoji,
                      style: const TextStyle(fontSize: 30)),
                  const SizedBox(width: 5),
                  Text('${_found[e.key] ?? 0}/${e.value}',
                      style: TextStyle(
                          color: (_found[e.key] ?? 0) >= e.value
                              ? _leaf
                              : _ink,
                          fontSize: 19,
                          fontWeight: FontWeight.w900)),
                  if ((_found[e.key] ?? 0) >= e.value)
                    const Icon(Icons.check_circle_rounded,
                        color: _leaf, size: 20),
                ]),
            ]),
          ),
        ]),
      ),
      // Viewfinder board.
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1206).withOpacity(0.72),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: _gold.withOpacity(0.8), width: 2.5),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(0.45),
                    blurRadius: 20,
                    offset: const Offset(0, 10)),
              ],
            ),
            child: LayoutBuilder(builder: (context, box) {
              const gap = 8.0;
              final tileW = (box.maxWidth - gap * (lvl.cols - 1)) / lvl.cols;
              final tileH = (box.maxHeight - gap * (lvl.rows - 1)) / lvl.rows;
              final tile = min(tileW, tileH);
              return Center(
                child: SizedBox(
                  width: tile * lvl.cols + gap * (lvl.cols - 1),
                  height: tile * lvl.rows + gap * (lvl.rows - 1),
                  child: Stack(children: [
                    for (var i = 0; i < lvl.tiles.length; i++)
                      Positioned(
                        left: (i % lvl.cols) * (tile + gap),
                        top: (i ~/ lvl.cols) * (tile + gap),
                        width: tile,
                        height: tile,
                        child: _tile(i, tile),
                      ),
                  ]),
                ),
              );
            }),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _powerButton('Hint', Icons.lightbulb_rounded, _hintPowerUp),
          const SizedBox(width: 12),
          _powerButton('+3 Film', Icons.camera_roll_rounded, _extraFilm),
          const SizedBox(width: 12),
          _powerButton('Restart', Icons.refresh_rounded,
              () => _startLevel(lvl.level),
              ad: false),
        ]),
      ),
      const BannerAdBox(),
    ]);
  }

  Widget _powerButton(String label, IconData icon, VoidCallback onTap,
      {bool ad = true}) {
    return _PressScale(
      onTap: onTap,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: _cream.withOpacity(0.96),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 10,
                offset: const Offset(0, 5)),
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: _sunset, size: 23),
          const SizedBox(width: 6),
          Text(label,
              style: const TextStyle(
                  color: _ink, fontSize: 16, fontWeight: FontWeight.w900)),
          if (ad) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: _leaf,
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text('AD',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w900)),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _tile(int i, double size) {
    final lvl = _lvl!;
    final animal = kAnimals[lvl.tiles[i]];
    final snapped = _snapped.contains(i);
    final missed = _missed.contains(i);
    final hinted = _hintTile == i;
    final flashing = _flashTile == i;
    final shaking = _shakeTile == i;
    return _PressScale(
      onTap: () => _tapTile(i),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: shaking ? -1 : 0, end: 0),
        duration: const Duration(milliseconds: 320),
        curve: Curves.elasticOut,
        builder: (_, v, child) =>
            Transform.translate(offset: Offset(v * 7, 0), child: child),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: snapped
                  ? const [Color(0xFFB7E4C7), Color(0xFF40916C)]
                  : missed
                      ? const [Color(0xFFD8C3A5), Color(0xFFA68A64)]
                      : [
                          Color(animal.color).withOpacity(0.95),
                          Color(animal.color).withOpacity(0.65),
                        ],
            ),
            borderRadius: BorderRadius.circular(size * 0.28),
            border: Border.all(
              color: hinted
                  ? Colors.white
                  : Colors.white.withOpacity(0.65),
              width: hinted ? 3.5 : 2,
            ),
            boxShadow: [
              if (hinted)
                BoxShadow(
                    color: _gold.withOpacity(0.95),
                    blurRadius: 18,
                    spreadRadius: 3),
              BoxShadow(
                  color: Colors.black.withOpacity(0.3),
                  blurRadius: 6,
                  offset: const Offset(0, 3)),
            ],
          ),
          child: Stack(alignment: Alignment.center, children: [
            // Glossy highlight.
            Positioned(
              top: size * 0.08,
              left: size * 0.12,
              child: Container(
                width: size * 0.42,
                height: size * 0.2,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Opacity(
              opacity: missed ? 0.45 : 1,
              child: Text(animal.emoji,
                  style: TextStyle(fontSize: size * 0.58)),
            ),
            if (snapped)
              Positioned(
                right: 3,
                top: 3,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                      color: Colors.white, shape: BoxShape.circle),
                  child: const Icon(Icons.check_rounded,
                      color: _leaf, size: 15),
                ),
              ),
            if (missed)
              const Icon(Icons.close_rounded,
                  color: Color(0xFF8D2B1D), size: 30),
            if (flashing)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.85),
                    borderRadius: BorderRadius.circular(size * 0.28),
                  ),
                  child: const Icon(Icons.photo_camera_rounded,
                      color: _ink, size: 30),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _moreGamesScreen() {
    return Column(children: [
      _topBar('More Games'),
      if (_moreGamesLoading)
        const Padding(
          padding: EdgeInsets.only(bottom: 6),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(color: _gold, strokeWidth: 3),
          ),
        ),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: 0.82,
          ),
          itemCount: _moreGames.length,
          itemBuilder: (_, i) {
            final game = _moreGames[i];
            return _PressScale(
              onTap: () => _openStore(game),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _cream.withOpacity(0.97),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(0.3),
                        blurRadius: 10,
                        offset: const Offset(0, 5)),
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
                          color: game.colors.last,
                          alignment: Alignment.center,
                          child: Text(game.emoji,
                              style: const TextStyle(fontSize: 44)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(game.name,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: _ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          height: 1.1)),
                ]),
              ),
            );
          },
        ),
      ),
      const BannerAdBox(),
    ]);
  }

  // ---------------- popups ----------------

  Widget _popupCard(List<Widget> children) {
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.7, end: 1),
        duration: const Duration(milliseconds: 380),
        curve: Curves.elasticOut,
        builder: (_, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 30),
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
          decoration: BoxDecoration(
            color: _cream,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: _gold, width: 3),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withOpacity(0.5),
                  blurRadius: 30,
                  offset: const Offset(0, 14)),
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }

  Widget _dim(Widget child) {
    return Positioned.fill(
      child: Container(color: Colors.black.withOpacity(0.55), child: child),
    );
  }

  Widget _winPopup() {
    final lvl = _lvl!;
    final stars = _stars[lvl.level] ?? 1;
    return _dim(_popupCard([
      const Text('🎉', style: TextStyle(fontSize: 54)),
      const SizedBox(height: 6),
      const Text('Album Complete!',
          style: TextStyle(
              color: _ink, fontSize: 28, fontWeight: FontWeight.w900)),
      const SizedBox(height: 6),
      Text('Level ${lvl.level}  •  Score $_score  •  Film left $_filmLeft',
          style: const TextStyle(
              color: Color(0xFF6B4A26),
              fontSize: 16,
              fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var s = 0; s < 3; s++)
          Icon(Icons.star_rounded,
              size: s == 1 ? 54 : 42,
              color: s < stars ? _gold : const Color(0xFFD8C3A5)),
      ]),
      const SizedBox(height: 18),
      _bigButton('NEXT LEVEL', Icons.arrow_forward_rounded, _nextLevel),
      const SizedBox(height: 12),
      _menuButton('Home', Icons.home_rounded, _goHome),
    ]));
  }

  Widget _losePopup() {
    return _dim(_popupCard([
      const Text('🎞️', style: TextStyle(fontSize: 54)),
      const SizedBox(height: 6),
      const Text('Out of Film!',
          style: TextStyle(
              color: _ink, fontSize: 28, fontWeight: FontWeight.w900)),
      const SizedBox(height: 6),
      Text('Level ${_lvl!.level}  •  Score $_score',
          style: const TextStyle(
              color: Color(0xFF6B4A26),
              fontSize: 16,
              fontWeight: FontWeight.w700)),
      const SizedBox(height: 18),
      if (!_secondChanceUsed) ...[
        _bigButton('+5 FILM (AD)', Icons.camera_roll_rounded, _secondChance),
        const SizedBox(height: 12),
      ],
      _bigButton('TRY AGAIN', Icons.refresh_rounded,
          () => _startLevel(_lvl!.level),
          colors: const [Color(0xFF95D5B2), _leaf]),
      const SizedBox(height: 12),
      _menuButton('Home', Icons.home_rounded, _goHome),
    ]));
  }

  Widget _pausePopup() {
    return _dim(_popupCard([
      const Text('⏸️', style: TextStyle(fontSize: 48)),
      const SizedBox(height: 6),
      const Text('Paused',
          style: TextStyle(
              color: _ink, fontSize: 28, fontWeight: FontWeight.w900)),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.center,
        children: [
          _toggleRow('Music', Icons.music_note_rounded, _musicOn,
              _toggleMusic),
          _toggleRow('Sound', Icons.volume_up_rounded, _soundOn,
              _toggleSound),
        ],
      ),
      const SizedBox(height: 18),
      _bigButton('RESUME', Icons.play_arrow_rounded, () {
        _playSfx('click');
        setState(() => _paused = false);
      }),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _menuButton('Restart', Icons.refresh_rounded, () {
          setState(() => _paused = false);
          _startLevel(_lvl!.level);
        }),
        const SizedBox(width: 12),
        _menuButton('Home', Icons.home_rounded, _goHome),
      ]),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _screen == _Screen.home || _screen == _Screen.splash,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        body: Stack(children: [
          const Positioned.fill(child: _SavannaBackground()),
          SafeArea(
            child: switch (_screen) {
              _Screen.splash => _splashScreen(),
              _Screen.home => _homeScreen(),
              _Screen.howTo => _howToScreen(),
              _Screen.levels => _levelsScreen(),
              _Screen.playing => _playingScreen(),
              _Screen.moreGames => _moreGamesScreen(),
            },
          ),
          if (_screen == _Screen.playing && _paused) _pausePopup(),
          if (_screen == _Screen.playing && _ended && _won) _winPopup(),
          if (_screen == _Screen.playing && _ended && !_won) _losePopup(),
          if (_adBusy)
            _dim(const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(color: _gold, strokeWidth: 4),
                SizedBox(height: 16),
                Text('Loading ad...',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800)),
              ]),
            )),
          if (_toastMsg != null)
            Positioned(
              left: 24,
              right: 24,
              bottom: 76,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    color: _ink.withOpacity(0.92),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _gold, width: 1.5),
                  ),
                  child: Text(_toastMsg!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: _cream,
                          fontSize: 15,
                          fontWeight: FontWeight.w800)),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Button press feedback: quick scale-down on tap.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;
  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.93 : 1,
        duration: const Duration(milliseconds: 110),
        child: widget.child,
      ),
    );
  }
}

/// Sunset savanna: gradient sky, big sun, acacia silhouettes, grass.
class _SavannaBackground extends StatelessWidget {
  const _SavannaBackground();
  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _SavannaPainter(), child: const SizedBox.expand());
  }
}

class _SavannaPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF3D1D5E),
          Color(0xFF9D3B63),
          Color(0xFFE76F51),
          Color(0xFFF4A261),
          Color(0xFFE9C46A),
        ],
        stops: [0, 0.32, 0.58, 0.8, 1],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);

    // Sun with glow.
    final sunC = Offset(size.width * 0.78, size.height * 0.24);
    canvas.drawCircle(
        sunC,
        size.width * 0.24,
        Paint()
          ..color = const Color(0xFFFFD166).withOpacity(0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 40));
    canvas.drawCircle(
        sunC, size.width * 0.13, Paint()..color = const Color(0xFFFFE3A3));

    // Distant hills.
    final hill = Paint()..color = const Color(0xFF7A3B2E).withOpacity(0.75);
    final hp = Path()
      ..moveTo(0, size.height * 0.72)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.6,
          size.width * 0.55, size.height * 0.72)
      ..quadraticBezierTo(size.width * 0.8, size.height * 0.82,
          size.width, size.height * 0.7)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(hp, hill);

    // Ground.
    final ground = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF8A5A2B), Color(0xFF4A2C10)],
      ).createShader(Rect.fromLTWH(0, size.height * 0.8, size.width,
          size.height * 0.2));
    canvas.drawRect(
        Rect.fromLTWH(0, size.height * 0.82, size.width, size.height * 0.18),
        ground);

    // Acacia trees (silhouette): trunk + flat canopy blobs.
    void tree(double x, double baseY, double h) {
      final paint = Paint()..color = const Color(0xFF2A1503);
      final trunk = Path()
        ..moveTo(x - h * 0.03, baseY)
        ..lineTo(x - h * 0.012, baseY - h * 0.62)
        ..lineTo(x + h * 0.012, baseY - h * 0.62)
        ..lineTo(x + h * 0.03, baseY)
        ..close();
      canvas.drawPath(trunk, paint);
      for (final dx in [-0.32, 0.0, 0.32]) {
        canvas.drawLine(
            Offset(x, baseY - h * 0.6),
            Offset(x + h * dx, baseY - h * 0.82),
            Paint()
              ..color = const Color(0xFF2A1503)
              ..strokeWidth = h * 0.035
              ..strokeCap = StrokeCap.round);
      }
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(x, baseY - h * 0.88),
              width: h * 1.25,
              height: h * 0.3),
          paint);
    }

    tree(size.width * 0.14, size.height * 0.9, size.height * 0.2);
    tree(size.width * 0.9, size.height * 0.96, size.height * 0.26);

    // Grass tufts.
    final grass = Paint()
      ..color = const Color(0xFF1E0F02)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final rng = Random(39);
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final y = size.height * (0.86 + rng.nextDouble() * 0.14);
      final h = 8 + rng.nextDouble() * 16;
      canvas.drawLine(Offset(x, y), Offset(x - 4, y - h), grass);
      canvas.drawLine(Offset(x, y), Offset(x + 1, y - h * 1.2), grass);
      canvas.drawLine(Offset(x, y), Offset(x + 5, y - h * 0.8), grass);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
