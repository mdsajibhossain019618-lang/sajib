import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'admin.dart' show cardBox, t;

/// Universal integration guide: any language/framework app can send
/// events to this dashboard with one HTTPS POST (Firestore REST).
/// Full copy-paste SDK files live in `sdk/` next to the dashboard code.
const Map<String, String> kSdkSnippets = {
  'Flutter': '''
// sdk/sajib_dashboard.dart file-ta project-e nin
final dash = SajibDashboard('prism_pop', '1.0.8', deviceId, apiKey);
await dash.install();   // prothombar khulle
await dash.appOpen();   // protibar khulle
await dash.gameStart();
await dash.gameEnd(score, level);''',
  'Kotlin/Java': '''
// sdk/SajibDashboard.kt file-ta project-e nin
val dash = SajibDashboard("prism_pop", "1.0.8", deviceId, apiKey)
dash.install()    // prothombar khulle
dash.appOpen()    // protibar khulle
dash.gameStart()
dash.gameEnd(score, level)''',
  'React Native': '''
// sdk/sajib-dashboard.js file-ta project-e nin
const dash = new SajibDashboard('prism_pop', '1.0.8', deviceId, apiKey);
await dash.install();
await dash.appOpen();
await dash.gameStart();
await dash.gameEnd(score, level);''',
  'Unity (C#)': '''
// sdk/SajibDashboard.cs file-ta scene-e bosan
dash.Install();
dash.AppOpen();
dash.GameStart();
dash.GameEnd(score, level);''',
  'Godot': '''
# sdk/sajib_dashboard.gd autoload korun
SajibDashboard.event("install")
SajibDashboard.event("app_open")
SajibDashboard.event("game_start")
SajibDashboard.event("game_end", score, level)''',
  'Web/Python/REST': '''
POST https://api.sajibplaystudio.com/api/events
Body: {"app":"prism_pop","type":"install",
 "deviceId":"phone-er-sthayi-id","appVersion":"1.0.8",
 "score":500,"level":3}
Type: install / app_open / game_start / game_end /
ad_banner / ad_interstitial / ad_rewarded / crash''',
};

class SdkGuidePage extends StatefulWidget {
  const SdkGuidePage({super.key});
  @override
  State<SdkGuidePage> createState() => _SdkGuidePageState();
}

class _SdkGuidePageState extends State<SdkGuidePage> {
  String _fw = kSdkSnippets.keys.first;
  String _msg = '';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Jekono language-e connect korun')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          cardBox(Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Universal SDK — sob framework-e cholbe',
                    style: t(17, FontWeight.w900)),
                const SizedBox(height: 8),
                Text(
                    'Flutter, Kotlin, Java, React Native, Unity, Godot, Web, Python — '
                    'jekono language-er app thekei dashboard-e user/score/level/ad data asbe. '
                    'Bisesh SDK lagbe na, sudhu ekta HTTPS POST (Go server).\n\n'
                    '1. Dashboard-e Game add/update diye game add korun (nam, logo, package, version).\n'
                    '2. Nicher framework beche code copy kore app-e bosan, app tag/version milan.\n'
                    '3. Prothombar khulle install, protibar app_open, khela suru/seshe game_start/game_end pathan.\n'
                    '4. App khullei dashboard-e real user/data dekhben. Play Store lagbe na test-er jonno.',
                    style: t(14, FontWeight.w600, Colors.white70)),
              ])),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final fw in kSdkSnippets.keys)
              ChoiceChip(
                label: Text(fw),
                selected: _fw == fw,
                onSelected: (_) => setState(() => _fw = fw),
              ),
          ]),
          const SizedBox(height: 12),
          cardBox(Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(kSdkSnippets[_fw]!,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontFamily: 'monospace')),
                const SizedBox(height: 12),
                SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.copy),
                      label: const Text('Code copy korun'),
                      onPressed: () async {
                        await Clipboard.setData(
                            ClipboardData(text: kSdkSnippets[_fw]!));
                        setState(() => _msg = 'Copy hoyeche — app-e paste korun.');
                      },
                    )),
                if (_msg.isNotEmpty)
                  Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(_msg,
                          style: t(13, FontWeight.w700,
                              const Color(0xFF46D26E)))),
              ])),
          const SizedBox(height: 12),
          cardBox(Text(
              'More Games + Remote Config pora (jekono language):\n'
              'GET .../documents/more_games?pageSize=200 — sob game nam/logo/version\n'
              'GET .../documents/remote_config/{app_tag} — interstitialEvery, '
              'na pele more_games/{packageId} theke nin, default 10.\n'
              'Puro SDK file: dashboard code-er sdk/ folder-e '
              '(Dart, Kotlin, JS, C#, GDScript, Python).',
              style: t(13, FontWeight.w600, Colors.white70))),
        ]),
      );
}
