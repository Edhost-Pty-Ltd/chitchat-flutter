import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/config/app_env.dart';
import '../../../core/errors/app_exception.dart';
import '../domain/gif.dart';

/// Tenor (Google) v2: what is trending and what matches a search.
///
/// The key is a build setting, never in the code:
/// `--dart-define=TENOR_API_KEY=...` (see AppEnv.tenorApiKey). Without one,
/// [configured] is false and the picker says GIFs are not set up yet.
class GifService {
  GifService({http.Client? client, String? apiKey})
      : _client = client ?? http.Client(),
        _key = apiKey ?? AppEnv.tenorApiKey;

  final http.Client _client;
  final String _key;

  static const _base = 'https://tenor.googleapis.com/v2';

  /// Names this app to Tenor (their `client_key`), for usage reports.
  static const _clientKey = 'chitchat';
  static const pageSize = 24;

  bool get configured => _key.isNotEmpty;

  Future<GifPage> trending({String? next}) => _get('featured', const {}, next);

  Future<GifPage> search(String query, {String? next}) => _get('search', {'q': query.trim()}, next);

  Future<GifPage> _get(String path, Map<String, String> extra, String? next) async {
    if (!configured) throw const AppException('GIFs are not set up yet.');
    final uri = Uri.parse('$_base/$path').replace(queryParameters: {
      'key': _key,
      'client_key': _clientKey,
      'limit': '$pageSize',
      // The mp4 plays in the chat; the small GIF fills the picker.
      'media_filter': 'mp4,tinygif',
      'contentfilter': 'medium',
      'country': 'ZA',
      'locale': 'en_ZA',
      ...extra,
      if (next != null && next.isNotEmpty) 'pos': next,
    });
    final http.Response res;
    try {
      res = await _client.get(uri).timeout(const Duration(seconds: 12));
    } catch (_) {
      throw const AppException('Could not load GIFs. Check your connection.');
    }
    if (res.statusCode != 200) {
      throw AppException(res.statusCode == 400 || res.statusCode == 403 ? 'GIFs are not available right now.' : 'Could not load GIFs.');
    }
    return parsePage(res.body);
  }

  /// Tenor's JSON to a page; results without a usable video are skipped.
  static GifPage parsePage(String body) {
    final json = jsonDecode(body);
    if (json is! Map) return const GifPage(items: []);
    final results = json['results'];
    final next = json['next'];
    return GifPage(
      items: [
        if (results is List)
          for (final r in results) ?Gif.fromTenor(r),
      ],
      next: next is String && next.isNotEmpty ? next : null,
    );
  }
}

final gifServiceProvider = Provider<GifService>((ref) => GifService());
