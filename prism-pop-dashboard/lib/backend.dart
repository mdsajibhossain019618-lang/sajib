// Go + PostgreSQL backend (backend-go/) connection settings + client.
//
// Hosting ekhono kena hoy ni, tai URL khali thake: tokhon dashboard
// ager moto Firebase thekei data ney (fallback). Hosting uthle owner
// Settings-e asol URL + owner token bosaben — token sudhu phone-e
// save hoy, APK-te kono secret nai. Go server na cholle-o Firebase
// fallback cholbe, dashboard blank hobe na.
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Example only — asol hosting URL owner Settings-e bosaben.
const String kBackendUrlPlaceholder = 'https://api.sajibplaystudio.com';

const String _kUrlKey = 'backend_url';
const String _kTokenKey = 'backend_owner_token';

/// 'api.example.com/' -> 'https://api.example.com' (no trailing /).
String normalizeBackendUrl(String raw) {
  var u = raw.trim();
  if (u.isEmpty) return '';
  if (!u.contains('://')) u = 'https://$u';
  while (u.endsWith('/')) {
    u = u.substring(0, u.length - 1);
  }
  return u;
}

class BackendSettings {
  const BackendSettings(this.url, this.token);
  final String url; // normalized, '' = Go server set kora nai
  final String token; // owner token, sudhu phone-e save
  bool get hasServer => url.isNotEmpty;
  bool get canReadStats => url.isNotEmpty && token.isNotEmpty;

  static Future<BackendSettings> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      return BackendSettings(
        normalizeBackendUrl(p.getString(_kUrlKey) ?? ''),
        (p.getString(_kTokenKey) ?? '').trim(),
      );
    } catch (_) {
      return const BackendSettings('', '');
    }
  }

  static Future<void> save(String url, String token) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kUrlKey, normalizeBackendUrl(url));
    await p.setString(_kTokenKey, token.trim());
  }
}

/// Thin HTTP client for backend-go routes. Every call returns null /
/// false on any failure (server down, wrong token, timeout) so the
/// caller can fall back to Firebase instead of blanking.
class GoBackend {
  GoBackend(this.settings);
  final BackendSettings settings;

  Future<Object?> _send(String method, String path,
      {bool auth = false, Object? body}) async {
    if (!settings.hasServer) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('${settings.url}$path');
      final req = await client
          .openUrl(method, uri)
          .timeout(const Duration(seconds: 10));
      if (auth) {
        req.headers.set('Authorization', 'Bearer ${settings.token}');
      }
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      return text.isEmpty ? true : jsonDecode(text);
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<bool> health() async {
    final r = await _send('GET', '/health');
    return r is Map && r['status'] == 'ok';
  }

  /// Owner stats route diye token thik ache kina jachai.
  Future<bool> tokenOk() async =>
      settings.canReadStats && await _send('GET', '/api/stats', auth: true) is List;

  Future<List<dynamic>?> events({int limit = 2000}) async {
    if (!settings.canReadStats) return null;
    final r = await _send('GET', '/api/events?limit=$limit', auth: true);
    return r is List ? r : null;
  }

  Future<List<dynamic>?> games() async {
    final r = await _send('GET', '/api/games');
    return r is List ? r : null;
  }

  Future<bool> putGame(Map<String, Object?> game) async =>
      settings.canReadStats &&
      await _send('PUT', '/api/games', auth: true, body: game) != null;

  Future<int?> interstitialEvery(String tag) async {
    final r = await _send('GET', '/api/config/$tag');
    if (r is Map && r['interstitialEvery'] is num) {
      return (r['interstitialEvery'] as num).toInt();
    }
    return null;
  }

  Future<bool> queueNotification(
          {required String app, required String title, required String body}) async =>
      settings.canReadStats &&
      await _send('POST', '/api/notifications',
              auth: true, body: {'App': app, 'Title': title, 'Body': body}) !=
          null;
}
