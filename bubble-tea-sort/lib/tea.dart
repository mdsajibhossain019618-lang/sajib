// Bubble Tea Sort pure game logic: pour-sort cups of flavoured tea.
// Each cup holds up to [kCapacity] layers (bottom -> top). Tap a cup,
// tap another: the top run of one flavour pours over if the target is
// empty or its top flavour matches and there is room. A level is won
// when every non-empty cup is full of a single flavour. All 90 bundled
// levels were solver-verified (BFS) before shipping; levels past 90
// recycle with a flavour rotation so play never ends.

const int kCapacity = 4;
const int kFlavourCount = 6;

const List<String> kFlavourNames = [
  'Taro',
  'Matcha',
  'Strawberry',
  'Mango',
  'Blueberry',
  'Milk Tea',
];

/// One pour move: cup [from] -> cup [to], moving [count] layers.
class Pour {
  const Pour(this.from, this.to, this.count);
  final int from;
  final int to;
  final int count;
  @override
  String toString() => 'Pour($from->$to x$count)';
}

class TeaLevel {
  const TeaLevel({
    required this.level,
    required this.cups,
    required this.minMoves,
    required this.moveLimit,
  });
  final int level;

  /// Layers per cup, bottom first. Values are flavour indexes 0..5.
  final List<List<int>> cups;
  final int minMoves;
  final int moveLimit;
  int get flavours => cups.expand((c) => c).toSet().length;
}

// Bundled solver-verified levels. Encoding: cups split by '|', layers
// bottom->top as flavour digits, '-' = empty cup.
const List<String> _kLevels = [
  '2102|0012|2110|-|-', // L1 min 9
  '1210|2100|0122|-|-', // L2 min 8
  '1210|2221|0010|-|-', // L3 min 8
  '1210|2012|2001|-|-', // L4 min 10
  '1012|2011|0202|-|-', // L5 min 10
  '3203|1030|1320|2112|-|-', // L6 min 12
  '3013|0312|3200|1221|-|-', // L7 min 11
  '0320|2332|2011|3011|-|-', // L8 min 10
  '3020|0211|3212|1033|-|-', // L9 min 12
  '1030|1123|2320|3012|-|-', // L10 min 13
  '0103|2122|0102|3331|-|-', // L11 min 11
  '0212|3133|2120|0013|-|-', // L12 min 12
  '1321|3231|0103|0220|-|-', // L13 min 13
  '1102|2130|2230|3103|-|-', // L14 min 12
  '2121|3331|1020|0023|-|-', // L15 min 10
  '4304|2023|0232|4104|1131|-|-', // L16 min 16
  '1034|0410|2312|4203|1423|-|-', // L17 min 16
  '4213|4440|2233|0013|0121|-|-', // L18 min 12
  '1103|2400|3414|4213|2320|-|-', // L19 min 15
  '2101|0232|4132|0344|4130|-|-', // L20 min 16
  '1431|2404|4002|0213|3321|-|-', // L21 min 14
  '4434|2213|4023|0213|1100|-|-', // L22 min 12
  '3320|1310|3124|4020|4142|-|-', // L23 min 16
  '1200|0104|3324|1242|4313|-|-', // L24 min 15
  '0213|0123|3322|4040|1414|-|-', // L25 min 14
  '2124|4301|1240|0243|3310|-|-', // L26 min 16
  '0243|2430|1004|1234|1213|-|-', // L27 min 16
  '1042|1341|3312|0204|2430|-|-', // L28 min 16
  '0113|2042|2214|0043|3143|-|-', // L29 min 15
  '0404|4332|4110|2203|1213|-|-', // L30 min 14
  '3143|2001|4124|4210|0323|-|-', // L31 min 16
  '1032|3440|0343|1201|1422|-|-', // L32 min 15
  '4301|2412|1314|3032|4200|-|-', // L33 min 16
  '2320|3414|3021|4102|1403|-|-', // L34 min 17
  '2402|1403|0132|0421|3143|-|-', // L35 min 17
  '1453|0550|4412|0320|3423|5121|-|-', // L36 min 18
  '5532|4320|4112|5341|5030|4210|-|-', // L37 min 20
  '1112|0203|3014|5234|0534|5542|-|-', // L38 min 17
  '1313|1502|4530|0225|0143|4542|-|-', // L39 min 20
  '0104|2224|5341|3351|5341|0052|-|-', // L40 min 16
  '2215|0513|1343|5042|4200|4153|-|-', // L41 min 18
  '3002|5102|4234|1145|5243|3510|-|-', // L42 min 18
  '3434|3541|3004|0522|2511|2510|-|-', // L43 min 18
  '3152|5001|0545|2132|3403|4241|-|-', // L44 min 19
  '2114|5142|0134|0432|0355|5203|-|-', // L45 min 19
  '0404|4332|0211|2435|2535|1051|-|-', // L46 min 19
  '1505|1144|3322|0240|2315|0534|-|-', // L47 min 16
  '1355|4042|2120|4004|5321|3153|-|-', // L48 min 18
  '5315|4240|1300|5202|3235|4114|-|-', // L49 min 18
  '3034|4450|4213|3511|5225|2001|-|-', // L50 min 16
  '1011|5522|3352|3430|4441|0205|-|-', // L51 min 14
  '0505|1351|0242|1132|3405|3424|-|-', // L52 min 20
  '4252|4130|3202|1301|5553|4014|-|-', // L53 min 18
  '3455|2503|2020|1511|3120|4443|-|-', // L54 min 16
  '1053|3425|1450|2233|1024|4510|-|-', // L55 min 18
  '0310|2513|2022|5351|5044|3441|-|-', // L56 min 17
  '2201|4515|0130|2243|5533|4410|-|-', // L57 min 15
  '2154|2435|1301|2234|5130|0045|-|-', // L58 min 18
  '1030|5454|1252|2012|1434|3503|-|-', // L59 min 21
  '2205|1424|3511|0130|4350|3254|-|-', // L60 min 18
  '4541|2033|2254|5150|1203|3140|-|-', // L61 min 18
  '0323|2455|2241|4103|3410|1550|-|-', // L62 min 17
  '1555|2421|3014|0053|1223|4304|-|-', // L63 min 16
  '1133|0224|4312|5551|5302|4040|-|-', // L64 min 15
  '1054|0455|1235|3443|0231|0212|-|-', // L65 min 19
  '0343|0521|5202|3544|3111|5402|-|-', // L66 min 18
  '3222|5343|4132|5510|0454|1001|-|-', // L67 min 16
  '5120|4521|3304|3351|5420|0421|-|-', // L68 min 18
  '3340|0120|1245|2353|5214|5041|-|-', // L69 min 18
  '4324|0153|5012|4302|3515|1420|-|-', // L70 min 19
  '0103|3445|1134|0254|3552|2102|-|-', // L71 min 17
  '0014|5554|4132|3302|3512|2140|-|-', // L72 min 16
  '1341|2025|2350|0105|3444|5231|-|-', // L73 min 18
  '2210|3445|1312|3350|2545|0140|-|-', // L74 min 18
  '4112|3305|3015|2204|1342|5504|-|-', // L75 min 16
  '2404|2045|5104|0315|5311|3232|-|-', // L76 min 19
  '1325|5513|4032|4210|4402|3501|-|-', // L77 min 19
  '5131|4504|0314|2230|2410|2355|-|-', // L78 min 19
  '3015|2224|5012|5304|4031|4531|-|-', // L79 min 18
  '3410|0531|3403|2025|4145|2521|-|-', // L80 min 20
  '0424|1353|1201|0354|1225|0543|-|-', // L81 min 21
  '2420|5330|3413|2411|4552|0105|-|-', // L82 min 17
  '2004|5402|3035|5152|1241|1334|-|-', // L83 min 18
  '0213|3414|1040|5255|3202|1453|-|-', // L84 min 20
  '4552|3321|5422|3051|0430|1014|-|-', // L85 min 17
  '2524|3500|1221|5434|5033|1401|-|-', // L86 min 18
  '1500|3503|2514|2542|4124|3031|-|-', // L87 min 20
  '4554|2133|1302|5234|0415|2010|-|-', // L88 min 18
  '1100|4504|0534|2115|2325|4323|-|-', // L89 min 17
  '0355|5132|4342|0210|0154|1324|-|-', // L90 min 20
];

const List<int> _kMinMoves = [
  9,
  8,
  8,
  10,
  10,
  12,
  11,
  10,
  12,
  13,
  11,
  12,
  13,
  12,
  10,
  16,
  16,
  12,
  15,
  16,
  14,
  12,
  16,
  15,
  14,
  16,
  16,
  16,
  15,
  14,
  16,
  15,
  16,
  17,
  17,
  18,
  20,
  17,
  20,
  16,
  18,
  18,
  18,
  19,
  19,
  19,
  16,
  18,
  18,
  16,
  14,
  20,
  18,
  16,
  18,
  17,
  15,
  18,
  21,
  18,
  18,
  17,
  16,
  15,
  19,
  18,
  16,
  18,
  18,
  19,
  17,
  16,
  18,
  18,
  16,
  19,
  19,
  19,
  18,
  20,
  21,
  17,
  18,
  20,
  17,
  18,
  20,
  18,
  17,
  20
];

int get kBundledLevelCount => _kLevels.length;

/// Deterministic level for any level number >= 1 (unlimited play).
TeaLevel levelFor(int level) {
  final idx = (level - 1) % _kLevels.length;
  final cycle = (level - 1) ~/ _kLevels.length;
  final rotate = cycle % kFlavourCount;
  final cups = <List<int>>[
    for (final part in _kLevels[idx].split('|'))
      part == '-'
          ? <int>[]
          : [
              for (final ch in part.split(''))
                (int.parse(ch) + rotate) % kFlavourCount
            ],
  ];
  final minMoves = _kMinMoves[idx];
  final flavours = cups.expand((c) => c).toSet().length;
  // Generous but real limit: solver minimum + slack that tightens a
  // little on later cycles.
  final slack = (14 + flavours * 2 - cycle).clamp(10, 26);
  return TeaLevel(
    level: level,
    cups: cups,
    minMoves: minMoves,
    moveLimit: minMoves + slack,
  );
}

bool isCupDone(List<int> cup) =>
    cup.length == kCapacity && cup.every((f) => f == cup.first);

bool isSolved(List<List<int>> cups) =>
    cups.every((c) => c.isEmpty || isCupDone(c));

/// How many layers would pour from cup [from] to cup [to] (0 = illegal).
int pourCount(List<List<int>> cups, int from, int to) {
  if (from == to) return 0;
  final src = cups[from];
  final dst = cups[to];
  if (src.isEmpty || dst.length >= kCapacity) return 0;
  if (isCupDone(src)) return 0; // a finished cup stays sealed
  final top = src.last;
  if (dst.isNotEmpty && dst.last != top) return 0;
  var run = 0;
  for (var i = src.length - 1; i >= 0 && src[i] == top; i--) {
    run++;
  }
  final room = kCapacity - dst.length;
  return run < room ? run : room;
}

/// Apply a pour in place. Returns layers moved (0 = illegal, no change).
int applyPour(List<List<int>> cups, int from, int to) {
  final n = pourCount(cups, from, to);
  if (n == 0) return 0;
  final flavour = cups[from].last;
  cups[from].removeRange(cups[from].length - n, cups[from].length);
  cups[to].addAll(List.filled(n, flavour));
  return n;
}

/// All legal, non-pointless pours (pouring a single-flavour cup into an
/// empty cup changes nothing, so it is not offered as a move/hint).
List<Pour> validPours(List<List<int>> cups) {
  final result = <Pour>[];
  for (var i = 0; i < cups.length; i++) {
    if (cups[i].isEmpty || isCupDone(cups[i])) continue;
    final single = cups[i].every((f) => f == cups[i].first);
    for (var j = 0; j < cups.length; j++) {
      if (single && cups[j].isEmpty) continue;
      final n = pourCount(cups, i, j);
      if (n > 0) result.add(Pour(i, j, n));
    }
  }
  return result;
}

bool isDeadEnd(List<List<int>> cups) =>
    !isSolved(cups) && validPours(cups).isEmpty;

List<List<int>> copyCups(List<List<int>> cups) =>
    [for (final c in cups) List<int>.of(c)];

String _key(List<List<int>> cups) {
  final parts = [for (final c in cups) c.join(',')]..sort();
  return parts.join('|');
}

/// BFS solver: returns the first pour of a shortest solution, or null
/// when unsolvable / beyond [nodeCap]. Used for the Hint power-up.
Pour? hintPour(List<List<int>> start, {int nodeCap = 250000}) {
  if (isSolved(start)) return null;
  final seen = <String>{_key(start)};
  var frontier = <(List<List<int>>, Pour)>[];
  for (final p in validPours(start)) {
    final next = copyCups(start);
    applyPour(next, p.from, p.to);
    if (isSolved(next)) return p;
    if (seen.add(_key(next))) frontier.add((next, p));
  }
  var nodes = 0;
  while (frontier.isNotEmpty) {
    final nextFrontier = <(List<List<int>>, Pour)>[];
    for (final (state, first) in frontier) {
      if (++nodes > nodeCap) return null;
      for (final p in validPours(state)) {
        final next = copyCups(state);
        applyPour(next, p.from, p.to);
        if (isSolved(next)) return first;
        if (seen.add(_key(next))) nextFrontier.add((next, first));
      }
    }
    frontier = nextFrontier;
  }
  return null;
}

/// Shortest solution length, or null when unsolvable / beyond cap.
/// Used by tests to re-verify every bundled level.
int? solveDepth(List<List<int>> start, {int nodeCap = 400000}) {
  if (isSolved(start)) return 0;
  final seen = <String>{_key(start)};
  var frontier = <List<List<int>>>[copyCups(start)];
  var depth = 0;
  var nodes = 0;
  while (frontier.isNotEmpty) {
    depth++;
    final nextFrontier = <List<List<int>>>[];
    for (final state in frontier) {
      if (++nodes > nodeCap) return null;
      for (final p in validPours(state)) {
        final next = copyCups(state);
        applyPour(next, p.from, p.to);
        if (isSolved(next)) return depth;
        if (seen.add(_key(next))) nextFrontier.add(next);
      }
    }
    frontier = nextFrontier;
  }
  return null;
}
