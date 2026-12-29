// Website management (Sajib Play Studio, Blogger) inside the owner
// dashboard: real post/page/comment counts + latest posts from the
// site's public feed, and a game-post form. Visitor numbers are NOT
// public on Blogger, so they show "সংযুক্ত নয়" until Google
// Analytics is connected — never a made-up number. A post made here
// is saved to Firebase queue + ready HTML; direct auto-publish to
// Blogger needs the owner's Blogger OAuth consent (no secret in APK).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'admin.dart' show AppLogo, cardBox, t;
import 'data.dart';

const kWebsiteUrl = 'https://sajibplaystudio.blogspot.com/';
const kBlogId = '6942683691623452650';

class SitePost {
  const SitePost(this.title, this.url, this.published);
  final String title;
  final String url;
  final String published;
}

class SiteReport {
  const SiteReport(
      {required this.posts,
      required this.pages,
      required this.comments,
      required this.latest});
  final int posts;
  final int pages;
  final int comments;
  final List<SitePost> latest;
}

/// Parse a Blogger JSON feed body. Pure, so it is unit-tested.
({int total, List<SitePost> entries}) parseBloggerFeed(String body) {
  final feed = (jsonDecode(body) as Map)['feed'] as Map? ?? const {};
  final total =
      int.tryParse('${(feed['openSearch\$totalResults'] as Map?)?['\$t']}') ??
          0;
  final entries = <SitePost>[];
  for (final e in (feed['entry'] as List? ?? const [])) {
    final m = e as Map;
    var url = '';
    for (final l in (m['link'] as List? ?? const [])) {
      if ((l as Map)['rel'] == 'alternate') url = '${l['href']}';
    }
    entries.add(SitePost(
      '${(m['title'] as Map?)?['\$t'] ?? ''}',
      url,
      '${(m['published'] as Map?)?['\$t'] ?? ''}'.split('T').first,
    ));
  }
  return (total: total, entries: entries);
}

Future<String?> _feed(String kind, int max) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final uri = Uri.parse(
        '${kWebsiteUrl}feeds/$kind/default?alt=json&max-results=$max');
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 15));
    final res = await req.close().timeout(const Duration(seconds: 30));
    final body = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 45));
    return res.statusCode == 200 ? body : null;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

Future<SiteReport?> fetchSiteReport() async {
  final posts = await _feed('posts', 10);
  if (posts == null) return null;
  final pages = await _feed('pages', 1);
  final comments = await _feed('comments', 1);
  final p = parseBloggerFeed(posts);
  return SiteReport(
    posts: p.total,
    pages: pages == null ? 0 : parseBloggerFeed(pages).total,
    comments: comments == null ? 0 : parseBloggerFeed(comments).total,
    latest: p.entries,
  );
}

/// Ready-to-publish HTML for a game post on the website.
String gamePostHtml(AppInfo g, String description) {
  final play =
      'https://play.google.com/store/apps/details?id=${g.packageId}';
  final desc = description.trim().isEmpty
      ? '${g.name} — Sajib Play Studio-r notun moja-r Android game. '
          'Free khelun, level par korun, bondhuder sathe score milan!'
      : description.trim();
  return '<div style="text-align:center">'
      '<h2>${g.name}</h2><p>$desc</p>'
      '<p>Version: ${g.version.isEmpty ? '1.0.0' : g.version}</p>'
      '<p><a href="$play" target="_blank" rel="noopener">'
      'Google Play theke download korun</a></p></div>';
}

class WebsiteTab extends StatefulWidget {
  const WebsiteTab({super.key, required this.catalog});
  final List<AppInfo> catalog;
  @override
  State<WebsiteTab> createState() => _WebsiteTabState();
}

class _WebsiteTabState extends State<WebsiteTab> {
  SiteReport? _report;
  bool _loading = true;
  String? _error;
  AppInfo? _game;
  final _desc = TextEditingController();
  String? _msg;
  bool _saving = false;
  List<String> _queued = const [];

  @override
  void initState() {
    super.initState();
    _game = widget.catalog.isEmpty ? null : widget.catalog.first;
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final prefs = await SharedPreferences.getInstance();
    final r = await fetchSiteReport();
    if (!mounted) return;
    setState(() {
      _queued = prefs.getStringList('website_post_queue_local') ?? const [];
      _report = r;
      _loading = false;
      _error = r == null
          ? 'Website report load hoy ni — internet check kore Retry din.'
          : null;
    });
  }

  Future<void> _savePost() async {
    final g = _game;
    if (g == null || _saving) return;
    setState(() {
      _saving = true;
      _msg = null;
    });
    final html = gamePostHtml(g, _desc.text);
    final r = await firestoreCreate('website_post_queue', {
      'title': g.name,
      'packageId': g.packageId,
      'version': g.version,
      'description': _desc.text.trim(),
      'html': html,
      'playUrl':
          'https://play.google.com/store/apps/details?id=${g.packageId}',
      'website': kWebsiteUrl,
    });
    final prefs = await SharedPreferences.getInstance();
    final q = [..._queued, '${g.name} — ${DateTime.now().day}/'
        '${DateTime.now().month} (queue)'];
    await prefs.setStringList('website_post_queue_local', q);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _queued = q;
      _msg = '$r. Post queue-te ache — Blogger-e auto publish hote '
          'owner-er Blogger permission (OAuth) connect lagbe. '
          'Ekhon "HTML copy" kore Blogger-e paste korlei publish hobe.';
    });
  }

  Widget _stat(String label, String value, IconData icon) => Expanded(
        child: cardBox(Column(children: [
          Icon(icon, color: const Color(0xFF7C5CFF), size: 26),
          const SizedBox(height: 6),
          Text(value, style: t(22, FontWeight.w900)),
          Text(label, style: t(12, FontWeight.w700, Colors.white60)),
        ])),
      );

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(children: [
          Expanded(
              child: Text('Website — Sajib Play Studio',
                  style: t(18, FontWeight.w900))),
          IconButton(
              icon: const Icon(Icons.refresh, color: Colors.white),
              onPressed: _load),
        ]),
        Text(kWebsiteUrl, style: t(13, FontWeight.w700, Colors.white60)),
        const SizedBox(height: 10),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          Text(_error!,
              style: t(13, FontWeight.w700, const Color(0xFFFF8A8A))),
        Row(children: [
          _stat('Post', r == null ? '-' : '${r.posts}', Icons.article),
          const SizedBox(width: 8),
          _stat('Page', r == null ? '-' : '${r.pages}', Icons.web),
          const SizedBox(width: 8),
          _stat('Comment', r == null ? '-' : '${r.comments}', Icons.comment),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          _stat('Visitor', 'সংযুক্ত নয়', Icons.people),
          const SizedBox(width: 8),
          _stat('Game post queue', '${_queued.length}', Icons.schedule),
        ]),
        const SizedBox(height: 6),
        Text(
            'Visitor report Blogger-e public na. Google Analytics '
            'connect korle ekhane real visitor asbe. Ekhon Blogger '
            'Stats-e dekhun.',
            style: t(12, FontWeight.w600, Colors.white54)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: () => launchUrl(Uri.parse(kWebsiteUrl),
                mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Website khulun'),
          ),
          OutlinedButton.icon(
            onPressed: () => launchUrl(
                Uri.parse('https://www.blogger.com/blog/stats/$kBlogId'),
                mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.bar_chart),
            label: const Text('Blogger Stats (visitor)'),
          ),
        ]),
        const SizedBox(height: 16),
        Text('Sesh post-gulo', style: t(16, FontWeight.w900)),
        const SizedBox(height: 6),
        if (r != null && r.latest.isEmpty)
          Text('Kono post nai', style: t(13, FontWeight.w600, Colors.white54)),
        for (final p in r?.latest ?? const <SitePost>[])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: cardBox(ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(p.title, style: t(15)),
              subtitle: Text(p.published,
                  style: t(12, FontWeight.w600, Colors.white54)),
              trailing: const Icon(Icons.open_in_new, color: Colors.white54),
              onTap: p.url.isEmpty
                  ? null
                  : () => launchUrl(Uri.parse(p.url),
                      mode: LaunchMode.externalApplication),
            )),
          ),
        const SizedBox(height: 16),
        Text('Dashboard theke game post korun', style: t(16, FontWeight.w900)),
        const SizedBox(height: 8),
        cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DropdownButtonFormField<AppInfo>(
            value: _game,
            dropdownColor: const Color(0xFF241B57),
            style: t(15),
            decoration: const InputDecoration(labelText: 'Game bachun'),
            items: [
              for (final g in widget.catalog)
                DropdownMenuItem(
                  value: g,
                  child: Row(children: [
                    AppLogo(info: g, size: 28),
                    const SizedBox(width: 8),
                    Text(g.name),
                  ]),
                ),
            ],
            onChanged: (v) => setState(() => _game = v),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _desc,
            maxLines: 3,
            style: t(15),
            decoration: const InputDecoration(
                labelText: 'Description (khali rakhle nije likhe dibe)'),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: _saving ? null : _savePost,
              icon: const Icon(Icons.publish),
              label: Text(_saving ? 'Save hocche...' : 'Post save korun'),
            ),
            OutlinedButton.icon(
              onPressed: _game == null
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(
                          text: gamePostHtml(_game!, _desc.text)));
                      if (mounted) {
                        setState(() => _msg =
                            'HTML copy hoyeche — Blogger-e notun post-e '
                            'paste kore publish korun.');
                      }
                    },
              icon: const Icon(Icons.copy),
              label: const Text('HTML copy'),
            ),
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                  Uri.parse(
                      'https://www.blogger.com/blog/post/edit/$kBlogId'),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.edit),
              label: const Text('Blogger-e post'),
            ),
          ]),
          if (_msg != null) ...[
            const SizedBox(height: 10),
            Text(_msg!,
                style: t(13, FontWeight.w700, const Color(0xFFFFD166))),
          ],
        ])),
        if (_queued.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Queue-te thaka post', style: t(16, FontWeight.w900)),
          for (final q in _queued)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: cardBox(Text(q, style: t(14))),
            ),
        ],
      ],
    );
  }
}
