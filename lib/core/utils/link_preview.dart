import 'dart:async';

import 'package:http/http.dart' as http;

/// Metadata fetched from a URL's Open Graph / Twitter card / HTML title tags.
class LinkMeta {
  const LinkMeta({
    this.title,
    this.description,
    this.imageUrl,
    required this.url,
  });
  final String? title;
  final String? description;
  final String? imageUrl;
  final String url;

  bool get hasContent =>
      title != null || description != null || imageUrl != null;
}

/// Simple in-memory cache so we don't re-fetch the same URL.
final _cache = <String, LinkMeta>{};

/// Fetch OG/twitter/title metadata from [url]. Returns null on any error.
/// Results are cached for the lifetime of the app process.
Future<LinkMeta?> fetchLinkMeta(String url) async {
  if (_cache.containsKey(url)) return _cache[url];

  try {
    final uri = Uri.parse(url);
    if (!uri.hasScheme || (!uri.scheme.startsWith('http'))) return null;

    final response = await http
        .get(
          uri,
          headers: {'User-Agent': 'Mozilla/5.0 (compatible; ChitChat/1.0)'},
        )
        .timeout(const Duration(seconds: 5));

    if (response.statusCode != 200) return null;

    final html = response.body;
    final meta = LinkMeta(
      url: url,
      title:
          _ogOrMeta(html, 'og:title') ??
          _ogOrMeta(html, 'twitter:title') ??
          _htmlTitle(html),
      description:
          _ogOrMeta(html, 'og:description') ??
          _ogOrMeta(html, 'twitter:description'),
      imageUrl: _ogOrMeta(html, 'og:image') ?? _ogOrMeta(html, 'twitter:image'),
    );

    _cache[url] = meta;
    return meta.hasContent ? meta : null;
  } catch (_) {
    return null;
  }
}

/// Invalidate cache entry (e.g., on retry).
void invalidateLinkMeta(String url) => _cache.remove(url);

// ── parsers ──────────────────────────────────────────────────────────────────

String? _ogOrMeta(String html, String property) {
  // <meta property="og:title" content="..." />
  // <meta name="twitter:title" content="..." />
  final patterns = [
    RegExp(
      'property=["\']${RegExp.escape(property)}["\'][^>]*content=["\']([^"\']+)["\']',
      caseSensitive: false,
    ),
    RegExp(
      'content=["\']([^"\']+)["\'][^>]*property=["\']${RegExp.escape(property)}["\']',
      caseSensitive: false,
    ),
    RegExp(
      'name=["\']${RegExp.escape(property)}["\'][^>]*content=["\']([^"\']+)["\']',
      caseSensitive: false,
    ),
    RegExp(
      'content=["\']([^"\']+)["\'][^>]*name=["\']${RegExp.escape(property)}["\']',
      caseSensitive: false,
    ),
  ];
  for (final p in patterns) {
    final m = p.firstMatch(html);
    if (m != null) return _decode(m.group(1)?.trim());
  }
  return null;
}

String? _htmlTitle(String html) {
  final m = RegExp(
    r'<title[^>]*>([^<]+)</title>',
    caseSensitive: false,
  ).firstMatch(html);
  return m != null ? _decode(m.group(1)?.trim()) : null;
}

/// Basic HTML entity decode for the most common cases.
String? _decode(String? s) {
  if (s == null || s.isEmpty) return null;
  return s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
        final code = int.tryParse(m.group(1)!);
        return code != null ? String.fromCharCode(code) : m.group(0)!;
      });
}
