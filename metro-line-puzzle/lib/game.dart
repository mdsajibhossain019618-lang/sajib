import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'backend.dart';
import 'metro.dart';
import 'more_games.dart';
import 'push.dart';

const navy = Color(0xFF0B1D3A);
const navy2 = Color(0xFF12305E);
const teal = Color(0xFF00C2A8);
const coral = Color(0xFFFF6B57);
const gold = Color(0xFFFFC94D);
const sky = Color(0xFF38C8FF);

enum Screen { splash, home, howto, levels, game, more }

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  Screen screen = Screen.splash;
  SharedPreferences? prefs;
  int level = 1, unlocked = 1, coins = 100, best = 0, score = 0;
  bool musicOn = true, soundOn = true;
  MetroBoard? board;
  int movesLeft = 0, timeLeft = 0;
  Timer? timer;
  bool won = false, lost = false, secondChanceUsed = false, adLoading = false;
  int? hintIdx;
  final rng = Random();
  final AudioPlayer music = AudioPlayer();
  final List<AudioPlayer> pool = List.generate(4, (_) => AudioPlayer());
  int poolIdx = 0;
  late final AnimationController pulse =
      AnimationController(vsync: this, duration: const Duration(seconds: 2))
        ..repeat(reverse: true);
  late final AnimationController trainAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PushService.instance.foregroundMessage.addListener(_onPush);
    _load();
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted && screen == Screen.splash) {
        setState(() => screen = Screen.home);
      }
    });
  }

  void _onPush() {
    final msg = PushService.instance.foregroundMessage.value;
    final n = msg?.notification;
    if (n != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${n.title ?? ''} ${n.body ?? ''}')));
    }
  }

  Future<void> _load() async {
    prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      level = prefs!.getInt('level') ?? 1;
      unlocked = prefs!.getInt('unlocked') ?? 1;
      coins = prefs!.getInt('coins') ?? 100;
      best = prefs!.getInt('best') ?? 0;
      musicOn = prefs!.getBool('music') ?? true;
      soundOn = prefs!.getBool('sound') ?? true;
    });
    Backend.instance.log('app_open', {'level': level, 'coins': coins});
    PushService.instance.updateProfile(
        {'app': 'metro_line_puzzle', 'level': level, 'coins': coins});
    _startMusic();
  }

  Future<void> _startMusic() async {
    if (!musicOn) return;
    try {
      await music.setAsset('assets/audio/music.wav');
      await music.setLoopMode(LoopMode.one);
      await music.setVolume(0.55);
      await music.play();
    } catch (_) {}
  }

  void sfx(String name) {
    if (!soundOn) return;
    final p = pool[poolIdx++ % pool.length];
    () async {
      try {
        await p.setAsset('assets/audio/$name.wav');
        await p.play();
      } catch (_) {}
    }();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (musicOn) music.play();
      if (screen == Screen.game && !won && !lost) _startTimer();
    } else {
      music.pause();
      for (final p in pool) {
        p.pause();
      }
      timer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.foregroundMessage.removeListener(_onPush);
    timer?.cancel();
    pulse.dispose();
    trainAnim.dispose();
    music.dispose();
    for (final p in pool) {
      p.dispose();
    }
    super.dispose();
  }

  void _save() {
    prefs?.setInt('level', level);
    prefs?.setInt('unlocked', unlocked);
    prefs?.setInt('coins', coins);
    prefs?.setInt('best', best);
    prefs?.setBool('music', musicOn);
    prefs?.setBool('sound', soundOn);
  }

  void startLevel(int lv) {
    level = lv;
    final spec = specFor(lv);
    board = generate(lv, rng);
    movesLeft = spec.moves;
    timeLeft = spec.time;
    score = 0;
    won = false;
    lost = false;
    secondChanceUsed = false;
    hintIdx = null;
    screen = Screen.game;
    Backend.instance.log('game_start', {'level': lv});
    _save();
    setState(() {});
    _startTimer();
  }

  void _startTimer() {
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || screen != Screen.game || won || lost) return;
      setState(() => timeLeft--);
      if (timeLeft <= 0) _lose();
    });
  }

  void tapTile(int i) {
    if (board == null || won || lost) return;
    final t = board!.tiles[i];
    t.rot = (t.rot + 1) % 4;
    movesLeft--;
    hintIdx = null;
    sfx('rotate');
    final (visited, complete) = board!.trace();
    score = visited.length * 20;
    setState(() {});
    if (complete) {
      _win();
    } else if (movesLeft <= 0) {
      _lose();
    }
  }

  void _win() {
    won = true;
    timer?.cancel();
    final bonus = 50 + timeLeft + movesLeft * 2;
    score += bonus;
    coins += 30 + level;
    if (score > best) best = score;
    if (level >= unlocked) unlocked = level + 1;
    sfx('train');
    Future.delayed(const Duration(milliseconds: 350), () => sfx('win'));
    trainAnim.forward(from: 0);
    Backend.instance
        .log('level_complete', {'level': level, 'score': score, 'coins': coins});
    PushService.instance.updateProfile(
        {'app': 'metro_line_puzzle', 'level': level + 1, 'score': score});
    _save();
    setState(() {});
  }

  void _lose() {
    if (won) return;
    lost = true;
    timer?.cancel();
    sfx('lose');
    Backend.instance.log('level_failed', {'level': level, 'score': score});
    setState(() {});
  }

  void nextLevel() {
    final next = level + 1;
    if (level % 10 == 0) {
      Ads.instance.showInterstitial(() => startLevel(next));
    } else {
      startLevel(next);
    }
  }

  void rewarded(String kind, VoidCallback apply) {
    setState(() => adLoading = true);
    Ads.instance.showRewarded(onReward: () {
      if (!mounted) return;
      setState(() => adLoading = false);
      Backend.instance.log('powerup', {'kind': kind, 'level': level});
      apply();
    }, onUnavailable: () {
      if (!mounted) return;
      setState(() => adLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Ad ekhono ready na, ektu pore try korun')));
    });
  }

  void useHint() => rewarded('hint', () {
        final wrong = board!.path
            .where((i) => !tileCorrect(board!.tiles[i]))
            .toList();
        if (wrong.isNotEmpty) {
          hintIdx = wrong.first;
          sfx('hint');
          setState(() {});
        }
      });

  void useAuto() => rewarded('auto_rotate', () {
        var fixed = 0;
        for (final i in board!.path) {
          if (!tileCorrect(board!.tiles[i]) && fixed < 3) {
            board!.tiles[i].rot = 0;
            fixed++;
          }
        }
        sfx('rainbow');
        setState(() {});
        if (board!.solved) _win();
      });

  void useTime() => rewarded('extra_time', () {
        timeLeft += 30;
        movesLeft += 10;
        sfx('pop');
        setState(() {});
      });

  void secondChance() => rewarded('second_chance', () {
        secondChanceUsed = true;
        lost = false;
        timeLeft += 30;
        movesLeft += 15;
        Backend.instance.log('second_chance', {'level': level});
        setState(() {});
        _startTimer();
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(children: [
        const _Backdrop(),
        SafeArea(
          child: Column(children: [
            Expanded(child: _body()),
            const BannerAdBox(),
          ]),
        ),
        if (adLoading)
          Container(
            color: Colors.black54,
            child: const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(color: gold),
              SizedBox(height: 12),
              Text('TEST Ad loading...',
                  style: TextStyle(color: Colors.white, fontSize: 16)),
            ])),
          ),
      ]),
    );
  }

  Widget _body() {
    switch (screen) {
      case Screen.splash:
        return _splash();
      case Screen.home:
        return _home();
      case Screen.howto:
        return _howto();
      case Screen.levels:
        return _levels();
      case Screen.more:
        return _MoreGamesPage(onBack: () => setState(() => screen = Screen.home));
      case Screen.game:
        return _game();
    }
  }

  Widget _splash() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ScaleTransition(
            scale: Tween(begin: 0.94, end: 1.06).animate(pulse),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: Image.asset('assets/logo.png', width: 170, height: 170),
            ),
          ),
          const SizedBox(height: 20),
          const Text('Metro Line Puzzle',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.w900)),
          const Text('Track ghurao, train chalao!',
              style: TextStyle(color: sky, fontSize: 16)),
        ]),
      );

  Widget _topBar() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          _chip('🪙 $coins'),
          const SizedBox(width: 8),
          _chip('🏆 $best'),
          const Spacer(),
          IconButton(
            icon: Icon(musicOn ? Icons.music_note : Icons.music_off,
                color: Colors.white),
            onPressed: () {
              setState(() => musicOn = !musicOn);
              _save();
              if (musicOn) {
                _startMusic();
              } else {
                music.pause();
              }
            },
          ),
          IconButton(
            icon: Icon(soundOn ? Icons.volume_up : Icons.volume_off,
                color: Colors.white),
            onPressed: () {
              setState(() => soundOn = !soundOn);
              _save();
              if (soundOn) sfx('click');
            },
          ),
        ]),
      );

  Widget _chip(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.14),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white24)),
        child: Text(t,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold)),
      );

  Widget _bigButton(String label, Color color, VoidCallback onTap,
          {IconData? icon}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 6),
        child: SizedBox(
          width: double.infinity,
          height: 58,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              elevation: 8,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              textStyle:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            onPressed: () {
              sfx('click');
              onTap();
            },
            icon: Icon(icon ?? Icons.play_arrow, size: 26),
            label: Text(label),
          ),
        ),
      );

  Widget _home() => Column(children: [
        _topBar(),
        const Spacer(),
        ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.04).animate(pulse),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(36),
            child: Image.asset('assets/logo.png', width: 190, height: 190),
          ),
        ),
        const SizedBox(height: 16),
        const Text('Metro Line Puzzle',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w900,
                shadows: [Shadow(color: teal, blurRadius: 18)])),
        Text('Level $level • Track miliye train pouchao',
            style: const TextStyle(color: sky, fontSize: 16)),
        const SizedBox(height: 24),
        _bigButton('PLAY', coral, () => startLevel(level)),
        _bigButton('LEVELS', navy2, () => setState(() => screen = Screen.levels),
            icon: Icons.map),
        _bigButton('HOW TO PLAY', teal,
            () => setState(() => screen = Screen.howto),
            icon: Icons.help),
        _bigButton('MORE GAMES', const Color(0xFF7B4DFF),
            () => setState(() => screen = Screen.more),
            icon: Icons.apps),
        const Spacer(),
      ]);

  Widget _howto() => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          const Text('How to Play',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 20),
          for (final (icon, text) in [
            (Icons.touch_app, 'Track tile-e tap korle tile ghurbe'),
            (Icons.train, 'Bam station theke dan station porjonto line milao'),
            (Icons.lightbulb, 'Ujjol track mane train oi porjonto jete parbe'),
            (Icons.timer, 'Somoy ar move sesh howar age line complete koro'),
            (Icons.card_giftcard, 'Hint / Auto / +Time nite rewarded TEST ad dekho'),
          ])
            Card(
              color: Colors.white.withOpacity(0.12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: ListTile(
                leading: Icon(icon, color: gold, size: 30),
                title: Text(text,
                    style: const TextStyle(color: Colors.white, fontSize: 16)),
              ),
            ),
          const Spacer(),
          _bigButton('PLAY', coral, () => startLevel(level)),
          _bigButton('BACK', navy2, () => setState(() => screen = Screen.home),
              icon: Icons.arrow_back),
        ]),
      );

  Widget _levels() => Column(children: [
        _topBar(),
        const Text('Select Level',
            style: TextStyle(
                color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(20),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5, mainAxisSpacing: 12, crossAxisSpacing: 12),
            itemCount: max(unlocked + 10, 30),
            itemBuilder: (_, i) {
              final lv = i + 1;
              final open = lv <= unlocked;
              return InkWell(
                onTap: open ? () => startLevel(lv) : null,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: open
                        ? [teal, sky]
                        : [Colors.grey.shade700, Colors.grey.shade900]),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(color: Colors.black38, blurRadius: 6)
                    ],
                  ),
                  child: Center(
                      child: open
                          ? Text('$lv',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900))
                          : const Icon(Icons.lock, color: Colors.white70)),
                ),
              );
            },
          ),
        ),
        _bigButton('BACK', navy2, () => setState(() => screen = Screen.home),
            icon: Icons.arrow_back),
      ]);

  Widget _game() {
    final b = board!;
    final (visited, _) = b.trace();
    final visitedSet = visited.toSet();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(children: [
          IconButton(
              icon: const Icon(Icons.home, color: Colors.white),
              onPressed: () {
                timer?.cancel();
                setState(() => screen = Screen.home);
              }),
          _chip('Level $level'),
          const SizedBox(width: 6),
          _chip('⭐ $score'),
          const Spacer(),
          _chip('⏱ $timeLeft'),
          const SizedBox(width: 6),
          _chip('👆 $movesLeft'),
        ]),
      ),
      LinearProgressIndicator(
        value: visited.length / b.path.length,
        backgroundColor: Colors.white24,
        color: teal,
        minHeight: 8,
      ),
      const SizedBox(height: 10),
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: b.size,
                    mainAxisSpacing: 5,
                    crossAxisSpacing: 5),
                itemCount: b.tiles.length,
                itemBuilder: (_, i) {
                  final t = b.tiles[i];
                  final active = visitedSet.contains(i);
                  return GestureDetector(
                    onTap: () => tapTile(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                            colors: active
                                ? [const Color(0xFF0E5F56), teal]
                                : [navy2, const Color(0xFF0E2447)]),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: hintIdx == i
                                ? gold
                                : active
                                    ? Colors.white
                                    : Colors.white24,
                            width: hintIdx == i ? 3 : 1.4),
                        boxShadow: active
                            ? const [
                                BoxShadow(color: teal, blurRadius: 10)
                              ]
                            : null,
                      ),
                      child: CustomPaint(
                        painter: _TrackPainter(t.mask, active,
                            isStart: i == b.start, isEnd: i == b.end),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
      if (won || lost) _resultCard(),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _power(Icons.lightbulb, 'Hint', useHint),
          _power(Icons.auto_fix_high, 'Auto 3', useAuto),
          _power(Icons.timer, '+30s', useTime),
          _power(Icons.refresh, 'Restart', () => startLevel(level)),
        ]),
      ),
    ]);
  }

  Widget _power(IconData icon, String label, VoidCallback onTap) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 56,
            height: 56,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: gold,
                  foregroundColor: navy,
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18))),
              onPressed: () {
                sfx('select');
                onTap();
              },
              child: Icon(icon, size: 26),
            ),
          ),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(color: Colors.white, fontSize: 13)),
        ],
      );

  Widget _resultCard() => Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: won ? [teal, sky] : [coral, const Color(0xFFB71C1C)]),
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14)],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(won ? '🚆 Train Poucheche!' : '⏰ Somoy Sesh!',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w900)),
          Text('Score $score • Coins $coins',
              style: const TextStyle(color: Colors.white, fontSize: 16)),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (won)
              ElevatedButton(
                  onPressed: nextLevel, child: const Text('NEXT ▶')),
            if (!won && !secondChanceUsed)
              ElevatedButton(
                  onPressed: secondChance,
                  child: const Text('2nd Chance (Ad)')),
            const SizedBox(width: 10),
            ElevatedButton(
                onPressed: () => startLevel(level),
                child: const Text('RETRY')),
          ]),
        ]),
      );
}

class _TrackPainter extends CustomPainter {
  _TrackPainter(this.mask, this.active,
      {required this.isStart, required this.isEnd});
  final int mask;
  final bool active, isStart, isEnd;
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final ends = [
      Offset(center.dx, 0),
      Offset(size.width, center.dy),
      Offset(center.dx, size.height),
      Offset(0, center.dy),
    ];
    final rail = Paint()
      ..color = active ? Colors.white : const Color(0xFF9FB6D9)
      ..strokeWidth = size.width * 0.16
      ..strokeCap = StrokeCap.round;
    final inner = Paint()
      ..color = active ? gold : navy
      ..strokeWidth = size.width * 0.07
      ..strokeCap = StrokeCap.round;
    for (var d = 0; d < 4; d++) {
      if (mask & (1 << d) != 0) {
        canvas.drawLine(center, ends[d], rail);
        canvas.drawLine(center, ends[d], inner);
      }
    }
    canvas.drawCircle(center, size.width * 0.13,
        Paint()..color = active ? coral : sky);
    canvas.drawCircle(
        center,
        size.width * 0.13,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    if (isStart || isEnd) {
      final tp = TextPainter(
        text: TextSpan(
            text: isStart ? 'A' : 'B',
            style: TextStyle(
                color: Colors.white,
                fontSize: size.width * 0.3,
                fontWeight: FontWeight.w900)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas,
          Offset(size.width - tp.width - 3, 2));
    }
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.mask != mask || old.active != active;
}

class _Backdrop extends StatelessWidget {
  const _Backdrop();
  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF07142B), navy, Color(0xFF0A3B4D)],
          ),
        ),
        child: CustomPaint(painter: _CityPainter(), size: Size.infinite),
      );
}

class _CityPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(7);
    final paint = Paint()..color = Colors.white.withOpacity(0.5);
    for (var i = 0; i < 70; i++) {
      canvas.drawCircle(
          Offset(rng.nextDouble() * size.width,
              rng.nextDouble() * size.height * 0.5),
          rng.nextDouble() * 1.8 + 0.6,
          paint);
    }
    final building = Paint()..color = Colors.black.withOpacity(0.28);
    var x = 0.0;
    while (x < size.width) {
      final w = 30 + rng.nextDouble() * 50;
      final h = 60 + rng.nextDouble() * 130;
      canvas.drawRect(
          Rect.fromLTWH(x, size.height - h, w, h), building);
      final win = Paint()..color = gold.withOpacity(0.55);
      for (var wy = size.height - h + 10; wy < size.height - 12; wy += 16) {
        for (var wx = x + 6; wx < x + w - 8; wx += 14) {
          if (rng.nextBool()) canvas.drawRect(Rect.fromLTWH(wx, wy, 6, 8), win);
        }
      }
      x += w + 4;
    }
    // metro line curve
    final line = Paint()
      ..color = teal.withOpacity(0.35)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..moveTo(0, size.height * 0.78)
      ..quadraticBezierTo(size.width * 0.5, size.height * 0.62,
          size.width, size.height * 0.8);
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_) => false;
}

class _MoreGamesPage extends StatefulWidget {
  const _MoreGamesPage({required this.onBack});
  final VoidCallback onBack;
  @override
  State<_MoreGamesPage> createState() => _MoreGamesPageState();
}

class _MoreGamesPageState extends State<_MoreGamesPage> {
  List<MoreGame> games = kMoreGames;
  @override
  void initState() {
    super.initState();
    MoreGamesService.instance.cached().then((g) {
      if (mounted && g.isNotEmpty) setState(() => games = g);
    });
    MoreGamesService.instance.refresh().then((g) {
      if (mounted && g.isNotEmpty) setState(() => games = g);
    });
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: widget.onBack),
            const Text('More Games',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900)),
          ]),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.78),
            itemCount: games.length,
            itemBuilder: (_, i) {
              final g = games[i];
              return InkWell(
                onTap: () async {
                  Backend.instance
                      .log('more_games_click', {'game': g.name});
                  await launchUrl(Uri.parse(g.storeUrl),
                      mode: LaunchMode.externalApplication);
                },
                child: Column(children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(g.logoAsset,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                                decoration: BoxDecoration(
                                    gradient:
                                        LinearGradient(colors: g.colors)),
                                child: Center(
                                    child: Text(g.emoji,
                                        style:
                                            const TextStyle(fontSize: 40))),
                              )),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(g.name,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold)),
                ]),
              );
            },
          ),
        ),
      ]);
}
