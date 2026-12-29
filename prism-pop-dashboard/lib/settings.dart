// Server settings: Go backend hosting URL + owner token.
// URL khali thakle dashboard Firebase thekei chole (fallback).
import 'package:flutter/material.dart';

import 'backend.dart';

class ServerSettingsPage extends StatefulWidget {
  const ServerSettingsPage({super.key});
  @override
  State<ServerSettingsPage> createState() => _ServerSettingsPageState();
}

class _ServerSettingsPageState extends State<ServerSettingsPage> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  String _msg = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    BackendSettings.load().then((s) {
      if (!mounted) return;
      setState(() {
        _url.text = s.url;
        _token.text = s.token;
      });
    });
  }

  InputDecoration _dec(String label, String hint) => InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(color: Colors.white70),
        hintStyle: const TextStyle(color: Colors.white38),
      );

  Future<void> _save({bool test = false}) async {
    setState(() => _busy = true);
    await BackendSettings.save(_url.text, _token.text);
    final s = await BackendSettings.load();
    var msg = s.hasServer
        ? 'Save hoyeche. Ekhon data Go server thekei asbe.'
        : 'URL khali — Go server URL bosale live data asbe.';
    if (test && s.hasServer) {
      final go = GoBackend(s);
      if (!await go.health()) {
        msg = 'Server-e connect hoy ni — URL/hosting check korun. '
            'Totodin save kora data dekhabe.';
      } else if (s.token.isEmpty) {
        msg = 'Server cholche. Data dekhte owner token-o din.';
      } else if (await go.tokenOk()) {
        msg = 'Server cholche, token thik ache — Go backend connected.';
      } else {
        msg = 'Server cholche kintu token mile ni — token check korun.';
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = msg;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF171038),
        appBar: AppBar(
          title: const Text('Server Settings (Go backend)'),
          backgroundColor: const Color(0xFF1E1650),
          foregroundColor: Colors.white,
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF241B57),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Hosting URL (Go server)',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  const Text(
                      'Hosting kena hole asol URL ekhane bosan. '
                      'Khali thakle save kora data dekhabe.',
                      style: TextStyle(color: Colors.white60, fontSize: 13)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _url,
                    keyboardType: TextInputType.url,
                    style: const TextStyle(color: Colors.white),
                    decoration: _dec('Server URL', kBackendUrlPlaceholder),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _token,
                    obscureText: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: _dec('Owner token (server-er)',
                        'Hosting-e set kora OWNER_TOKEN'),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                      'Token sudhu ei phone-e save hoy, APK-te thake na. '
                      'Kauke pathaben na.',
                      style: TextStyle(color: Colors.white60, fontSize: 13)),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      onPressed: _busy ? null : () => _save(test: true),
                      child: Text(_busy
                          ? 'Check hocche…'
                          : 'Save + connection test korun'),
                    ),
                  ),
                  if (_msg.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_msg,
                          style: const TextStyle(
                              color: Color(0xFFFFC94D),
                              fontSize: 14,
                              fontWeight: FontWeight.w700)),
                    ),
                ]),
          ),
        ]),
      );
}
