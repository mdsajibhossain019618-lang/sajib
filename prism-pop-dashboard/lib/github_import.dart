// GitHub theke game dashboard-e ana: AI Studio (ba onno AI) diye game
// baniye GitHub-e upload dile, owner ekhane repo URL bosale dashboard
// nije repo pore nam, package, version, framework ar logo khuje form-e
// bosiye dey. Save korle game list + More Games-e jay, live data tag
// (package-er sesh ongsho) diye event ashe — user-ke khelar jonno dileo,
// Play Store-e upload korar poreo, package + tag eki thakle data cholbe.
//
// Public repo token charai pora jay (GitHub public API). Private repo
// hole owner chaile nijer GitHub token bosate paren — token sudhu
// phone-e save hoy, APK-te kono secret nai.
import 'dart:convert';
import 'dart:io';

class GithubRepoRef {
  const GithubRepoRef(this.owner, this.repo, {this.branch = '', this.path = ''});
  final String owner;
  final String repo;
  final String branch; // '' = default branch
  final String path; // monorepo hole game folder, '' = repo root
  String get url =>
      'https://github.com/$owner/$repo${path.isEmpty ? '' : '/tree/${branch.isEmpty ? 'main' : branch}/$path'}';
}

/// Parse: https://github.com/owner/repo[.git][/tree/branch/folder...]
/// ba sudhu owner/repo.
GithubRepoRef? parseGithubUrl(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return null;
  s = s.replaceFirst(RegExp(r'^git@github\.com:'), 'https://github.com/');
  if (!s.contains('://')) s = 'https://github.com/$s';
  final uri = Uri.tryParse(s);
  if (uri == null || !uri.host.contains('github.com')) return null;
  final seg = uri.pathSegments.where((e) => e.isNotEmpty).toList();
  if (seg.length < 2) return null;
  final owner = seg[0];
  var repo = seg[1];
  if (repo.endsWith('.git')) repo = repo.substring(0, repo.length - 4);
  var branch = '';
  var path = '';
  if (seg.length > 3 && seg[2] == 'tree') {
    branch = seg[3];
    path = seg.skip(4).join('/');
  }
  return GithubRepoRef(owner, repo, branch: branch, path: path);
}

class GithubGameInfo {
  String name = '';
  String packageId = '';
  String version = '';
  String framework = '';
  String logoBase64 = '';
  String description = '';
  bool hasEventCode = false; // dashboard event/SDK code repo-te ache kina
  String get tag =>
      packageId.isEmpty ? '' : packageId.split('.').last;
}

/// File content theke package/version ber kora (testable, network chara).
String? extractPackageId(String path, String content) {
  final p = path.toLowerCase();
  if (p.endsWith('build.gradle') || p.endsWith('build.gradle.kts')) {
    final m = RegExp(r'''applicationId\s*=?\s*["']([\w.]+)["']''')
        .firstMatch(content);
    if (m != null) return m.group(1);
  }
  if (p.endsWith('androidmanifest.xml')) {
    final m = RegExp(r'''package\s*=\s*["']([\w.]+)["']''').firstMatch(content);
    if (m != null) return m.group(1);
  }
  if (p.contains('capacitor.config')) {
    final m = RegExp(r'''appId\s*:\s*["']([\w.]+)["']''').firstMatch(content);
    return m?.group(1);
  }
  if (p.endsWith('project.godot')) {
    final m = RegExp(r'''package/unique_name\s*=\s*["']([\w.]+)["']''')
        .firstMatch(content);
    if (m != null) return m.group(1);
  }
  return null;
}

String? extractVersion(String path, String content) {
  final p = path.toLowerCase();
  String? clean(String? v) =>
      v?.split('+').first.trim();
  if (p.endsWith('pubspec.yaml')) {
    return clean(RegExp(r'^version:\s*(\S+)', multiLine: true)
        .firstMatch(content)
        ?.group(1));
  }
  if (p.endsWith('package.json')) {
    try {
      return clean('${(jsonDecode(content) as Map)['version'] ?? ''}');
    } catch (_) {
      return null;
    }
  }
  if (p.endsWith('build.gradle') || p.endsWith('build.gradle.kts')) {
    return RegExp(r'''versionName\s*=?\s*["']([\w.]+)["']''')
        .firstMatch(content)
        ?.group(1);
  }
  return null;
}

String? extractName(String path, String content) {
  final p = path.toLowerCase();
  if (p.endsWith('androidmanifest.xml')) {
    final m = RegExp(r'''android:label\s*=\s*["']([^"@][^"']*)["']''')
        .firstMatch(content);
    if (m != null) return m.group(1);
  }
  if (p.endsWith('pubspec.yaml')) {
    final n = RegExp(r'^name:\s*(\S+)', multiLine: true)
        .firstMatch(content)
        ?.group(1);
    if (n != null) return prettifyName(n);
  }
  if (p.endsWith('package.json')) {
    try {
      final n = '${(jsonDecode(content) as Map)['name'] ?? ''}';
      if (n.isNotEmpty) return prettifyName(n.split('/').last);
    } catch (_) {}
  }
  if (p.endsWith('project.godot')) {
    return RegExp(r'''config/name\s*=\s*["']([^"']+)["']''')
        .firstMatch(content)
        ?.group(1);
  }
  return null;
}

String prettifyName(String raw) => raw
    .replaceAll(RegExp(r'[-_]+'), ' ')
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');

String frameworkOf(List<String> paths) {
  bool has(String s) => paths.any((p) => p.toLowerCase().endsWith(s));
  if (has('pubspec.yaml')) return 'Flutter';
  if (has('project.godot')) return 'Godot';
  if (paths.any((p) => p.contains('ProjectSettings/'))) return 'Unity';
  if (has('capacitor.config.ts') || has('capacitor.config.json')) {
    return 'Capacitor (web)';
  }
  if (has('package.json')) return 'React Native / web';
  if (has('build.gradle') || has('build.gradle.kts')) return 'Android (Kotlin/Java)';
  return 'Ojana';
}

bool _isIconPath(String p) {
  final l = p.toLowerCase();
  if (!(l.endsWith('.png') || l.endsWith('.jpg') || l.endsWith('.webp'))) {
    return false;
  }
  return l.contains('ic_launcher') ||
      l.contains('/icon.') ||
      l.contains('app_icon') ||
      l.contains('logo') ||
      l.contains('assets/icon');
}

int _iconRank(String p) {
  final l = p.toLowerCase();
  if (l.contains('xxxhdpi')) return 0;
  if (l.contains('xxhdpi')) return 1;
  if (l.contains('ic_launcher')) return 2;
  if (l.contains('logo')) return 3;
  return 4;
}

/// Repo pore game-er tottho ana. Vul hole Bangla karon shoho throw.
Future<GithubGameInfo> fetchGithubGame(GithubRepoRef ref,
    {String token = ''}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  Future<(int, List<int>)> get(String url) async {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('Accept', 'application/vnd.github+json');
    req.headers.set('User-Agent', 'SajibPlayStudio-Dashboard');
    if (token.trim().isNotEmpty) {
      req.headers.set('Authorization', 'Bearer ${token.trim()}');
    }
    final res = await req.close().timeout(const Duration(seconds: 25));
    final bytes = await res
        .fold<List<int>>([], (a, b) => a..addAll(b))
        .timeout(const Duration(seconds: 40));
    return (res.statusCode, bytes);
  }

  try {
    final api = 'https://api.github.com/repos/${ref.owner}/${ref.repo}';
    final (code, body) = await get(api);
    if (code == 404) {
      throw 'Repo paoa jay ni — URL thik ache kina, repo public kina dekhun. Private hole GitHub token din.';
    }
    if (code == 403) {
      throw 'GitHub ekhon limit diyeche — kichukkhon pore abar try korun, ba token din.';
    }
    if (code != 200) throw 'GitHub error $code — abar try korun.';
    final repoJson = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
    final branch = ref.branch.isNotEmpty
        ? ref.branch
        : '${repoJson['default_branch'] ?? 'main'}';
    final info = GithubGameInfo()
      ..name = prettifyName(ref.path.isNotEmpty
          ? ref.path.split('/').last
          : '${repoJson['name'] ?? ref.repo}')
      ..description = '${repoJson['description'] ?? ''}';

    final (tCode, tBody) =
        await get('$api/git/trees/$branch?recursive=1');
    if (tCode != 200) throw 'Repo-r file list ana jay ni ($tCode).';
    final tree = (jsonDecode(utf8.decode(tBody)) as Map)['tree'] as List? ?? [];
    final prefix = ref.path.isEmpty ? '' : '${ref.path}/';
    final paths = <String>[
      for (final e in tree)
        if (e is Map && e['type'] == 'blob' && '${e['path']}'.startsWith(prefix))
          '${e['path']}'.substring(prefix.length),
    ];
    info.framework = frameworkOf(paths);
    info.hasEventCode = paths.any((p) {
      final l = p.toLowerCase();
      return l.contains('backend.dart') ||
          l.contains('sajib_dashboard') ||
          l.contains('dashboard_sdk') ||
          l.contains('prism_pop_events');
    });

    Future<String?> raw(String rel) async {
      final (c, b) = await get(
          'https://raw.githubusercontent.com/${ref.owner}/${ref.repo}/$branch/$prefix$rel');
      return c == 200 ? utf8.decode(b, allowMalformed: true) : null;
    }

    // Package/version/nam khujbo ei file-gulote, age nirdisto jayga.
    final wanted = <String>[
      for (final p in paths)
        if (p == 'pubspec.yaml' ||
            p == 'package.json' ||
            p == 'project.godot' ||
            p.endsWith('android/app/build.gradle') ||
            p.endsWith('android/app/build.gradle.kts') ||
            p.endsWith('app/build.gradle') ||
            p.endsWith('app/build.gradle.kts') ||
            p.endsWith('src/main/AndroidManifest.xml') ||
            p.contains('capacitor.config.'))
          p,
    ]..sort((a, b) => a.length.compareTo(b.length));
    for (final p in wanted.take(8)) {
      final content = await raw(p);
      if (content == null) continue;
      info.packageId = info.packageId.isEmpty
          ? (extractPackageId(p, content) ?? '')
          : info.packageId;
      if (info.version.isEmpty) info.version = extractVersion(p, content) ?? '';
      final n = extractName(p, content);
      if (n != null && n.isNotEmpty && p.endsWith('AndroidManifest.xml')) {
        info.name = n; // phone-e je nam dekhay setai asol
      }
    }
    if (info.packageId.isEmpty) {
      // Package na pele nam theke baniye di, owner form-e thik korte parben.
      final slug = info.name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      info.packageId = 'com.sajib.$slug';
    }
    if (info.version.isEmpty) info.version = '1.0.0';

    final icons = paths.where(_isIconPath).toList()
      ..sort((a, b) => _iconRank(a).compareTo(_iconRank(b)));
    for (final p in icons.take(3)) {
      final (c, b) = await get(
          'https://raw.githubusercontent.com/${ref.owner}/${ref.repo}/$branch/$prefix$p');
      if (c == 200 && b.isNotEmpty && b.length < 900000) {
        info.logoBase64 = base64Encode(b);
        break;
      }
    }
    return info;
  } finally {
    client.close();
  }
}
