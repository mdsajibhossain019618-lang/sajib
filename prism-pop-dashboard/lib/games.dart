import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'admin.dart' show AppLogo, cardBox, t;
import 'data.dart';
import 'github_import.dart';

/// Add a new game/app, or update an existing one (same package =
/// update, no duplicate). Saved on phone + sent to Firebase
/// `more_games` so every game's More Games page can show it.
class AddGamePage extends StatefulWidget {
  const AddGamePage({super.key, this.existing});
  final AppInfo? existing;
  @override
  State<AddGamePage> createState() => _AddGamePageState();
}

class _AddGamePageState extends State<AddGamePage> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _pkg =
      TextEditingController(text: widget.existing?.packageId ?? 'com.sajib.');
  late final _version = TextEditingController(
      text: (widget.existing?.version.isNotEmpty ?? false)
          ? widget.existing!.version
          : (widget.existing == null ? '1.0.0' : ''));
  late final _play =
      TextEditingController(text: widget.existing?.playUrl ?? '');
  final _ownerPw = TextEditingController();
  late final _github =
      TextEditingController(text: widget.existing?.githubUrl ?? '');
  final _ghToken = TextEditingController();
  String _ghInfo = '';
  String? _logoPath;
  String _logoBase64 = '';
  String _msg = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _logoBase64 = widget.existing?.logoBase64 ?? '';
    SharedPreferences.getInstance().then((p) {
      final tok = p.getString('github_token') ?? '';
      if (tok.isNotEmpty && mounted) _ghToken.text = tok;
    });
    final l = widget.existing?.logo ?? '';
    if (l.isNotEmpty && !l.startsWith('assets/')) _logoPath = l;
  }

  Future<void> _pick() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 256, maxHeight: 256, imageQuality: 85);
    if (x == null) return;
    final bytes = await File(x.path).readAsBytes();
    setState(() {
      _logoPath = x.path;
      _logoBase64 = base64Encode(bytes);
    });
  }

  /// One tap: GitHub link thakle age repo theke ene, tarpor ekbarei
  /// Save. Link khali thakle niche lekha tottho diyei Save.
  Future<void> _oneTap() async {
    if (_github.text.trim().isNotEmpty) {
      final ok = await _importGithub();
      if (!ok || !mounted) return;
    }
    await _save();
  }

  Future<bool> _importGithub() async {
    final ref = parseGithubUrl(_github.text);
    if (ref == null) {
      setState(() => _msg =
          'GitHub repo link thik moto din — jemon https://github.com/apnar-nam/game-nam');
      return false;
    }
    setState(() {
      _busy = true;
      _msg = 'GitHub repo porchi…';
    });
    try {
      final info = await fetchGithubGame(ref, token: _ghToken.text);
      final p = await SharedPreferences.getInstance();
      if (_ghToken.text.trim().isNotEmpty) {
        await p.setString('github_token', _ghToken.text.trim());
      }
      if (!mounted) return false;
      setState(() {
        _name.text = info.name;
        _pkg.text = info.packageId;
        _version.text = info.version;
        if (info.logoBase64.isNotEmpty) {
          _logoBase64 = info.logoBase64;
          _logoPath = null;
        }
        _ghInfo =
            '${info.framework} game paoa geche. Live data tag: ${info.tag}\n'
            '${info.hasEventCode ? 'Dashboard event code repo-te ache — user khellei live data asbe.' : 'Sotorko: dashboard event code repo-te pai ni — game-e SDK/event code bosale tobei live data asbe.'}\n'
            'Play Store-e upload korar poreo eki package + tag thakle data cholbe.';
        _msg = '';
      });
      return true;
    } catch (e) {
      if (mounted) setState(() => _msg = '$e');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final pkg = _pkg.text.trim();
    if (name.isEmpty || !pkg.contains('.') || pkg.endsWith('.')) {
      setState(() => _msg = 'Nam ar thik package name din (com.sajib.…)');
      return;
    }
    setState(() => _busy = true);
    final tag = pkg.split('.').last;
    final play = _play.text.trim().isNotEmpty
        ? _play.text.trim()
        : 'https://play.google.com/store/apps/details?id=$pkg';
    final entry = {
      'tag': tag, 'name': name, 'package': pkg,
      'logo': _logoPath ?? widget.existing?.logo ?? '',
      'logoBase64': _logoBase64,
      'version': _version.text.trim().isNotEmpty ? _version.text.trim() : (widget.existing?.version ?? '1.0.0'), 'playUrl': play, 'githubUrl': _github.text.trim(),
    };
    final p = await SharedPreferences.getInstance();
    final list = p.getStringList('extra_games') ?? [];
    list.removeWhere((r) => (jsonDecode(r) as Map)['package'] == pkg);
    list.add(jsonEncode(entry));
    await p.setStringList('extra_games', list);
    final version = _version.text.trim().isNotEmpty
        ? _version.text.trim()
        : (widget.existing?.version ?? '1.0.0');
    final remote = await saveMoreGame({
      'name': name, 'packageId': pkg, 'tag': tag,
      'version': version, 'playStoreUrl': play, 'githubUrl': _github.text.trim(),
      // Omit when unchanged/empty: merge-patch keeps the saved logo.
      if (_logoBase64.isNotEmpty) 'logoBase64': _logoBase64,
      'iconEmoji': '🎮',
      'enabled': true, 'order': 999,
    }, ownerEmail: p.getString('owner_email') ?? '',
        ownerPassword: _ownerPw.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = 'Save hoyeche — list-e dekhben. $remote';
    });
  }

  Future<void> _delete() async {
    final pkg = _pkg.text.trim();
    final p = await SharedPreferences.getInstance();
    final list = p.getStringList('extra_games') ?? [];
    list.removeWhere((r) => (jsonDecode(r) as Map)['package'] == pkg);
    await p.setStringList('extra_games', list);
    await saveMoreGame({
      'name': _name.text.trim(), 'packageId': pkg,
      'tag': pkg.split('.').last, 'enabled': false, 'order': 999,
    });
    if (mounted) Navigator.pop(context);
  }

  InputDecoration _dec(String label, [String? hint]) => InputDecoration(
      labelText: label, hintText: hint,
      labelStyle: const TextStyle(color: Colors.white70),
      hintStyle: const TextStyle(color: Colors.white38));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(widget.existing == null
                ? 'Notun game/app add korun'
                : 'Game update korun')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          cardBox(Column(children: [
            const Align(
                alignment: Alignment.centerLeft,
                child: Text('GitHub theke ene ekbare Save korun',
                    style: TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800))),
            const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                    'Repo link diye ekbar button chaplei nam, package, version, logo ene Save hoye jabe — alada Save chapte hobe na. User khellei live data asbe, Play Store-er poreo cholbe. Link na dile niche nije likhe Save korun.',
                    style: TextStyle(color: Colors.white70))),
            TextField(controller: _github, style: t(16),
                decoration: _dec('GitHub repo link',
                    'https://github.com/apnar-nam/game-nam')),
            TextField(controller: _ghToken, style: t(16), obscureText: true,
                decoration: _dec(
                    'GitHub token (sudhu private repo hole, phone-ei save hobe)')),
            if (_ghInfo.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(_ghInfo,
                          style: t(13, FontWeight.w700,
                              const Color(0xFF7DE8A3))))),
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(color: Colors.white24)),
            GestureDetector(
                onTap: _pick,
                child: (_logoBase64.isNotEmpty || _logoPath != null)
                    ? AppLogo(
                        info: AppInfo('', '', '', _logoPath ?? '',
                            logoBase64: _logoBase64),
                        size: 96)
                    : widget.existing != null
                        ? AppLogo(info: widget.existing, size: 96)
                        : const Icon(Icons.add_photo_alternate,
                            size: 80, color: Colors.white54)),
            TextButton(onPressed: _pick, child: const Text('Logo upload korun')),
            TextField(controller: _name, style: t(16), decoration: _dec('Game/app-er nam')),
            TextField(controller: _pkg, style: t(16), decoration: _dec('Package name', 'com.sajib.amar_game')),
            TextField(controller: _version, style: t(16), decoration: _dec('Version', '1.0.0')),
            TextField(controller: _play, style: t(16),
                decoration: _dec('Play Store link (khali rakhle package diye nije banbe)')),
            TextField(controller: _ownerPw, style: t(16), obscureText: true,
                decoration: _dec('Owner Go server password (More Games-e direct pathate)')),
            const SizedBox(height: 16),
            SizedBox(
                width: double.infinity, height: 56,
                child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _github,
                    builder: (_, v, __) => FilledButton.icon(
                        onPressed: _busy ? null : _oneTap,
                        icon: const Icon(Icons.cloud_download),
                        label: Text(_busy
                            ? 'Kaj hocche…'
                            : v.text.trim().isNotEmpty
                                ? 'GitHub theke ene Save korun'
                                : 'Save korun')))),
            if (widget.existing != null)
              TextButton(
                  onPressed: _busy ? null : _delete,
                  child: const Text('List theke bad din',
                      style: TextStyle(color: Color(0xFFFF8A8A)))),
            if (_msg.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_msg,
                      style: t(13, FontWeight.w700, const Color(0xFFFFC94D)))),
          ])),
        ]),
      );
}
