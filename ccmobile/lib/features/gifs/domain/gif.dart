/// A GIF from Tenor, as it travels in a message (the `gif` map) and in the picker.
///
/// [url] is the looping video (mp4) that plays in the chat, [previewUrl] a
/// small animated GIF for the picker and while the video loads. Both must be
/// on Tenor's media hosts: the Firestore rules refuse any other address, and
/// the app never loads one from a message either (see [isTenorUrl]).
class Gif {
  const Gif({
    required this.id,
    required this.url,
    required this.previewUrl,
    required this.width,
    required this.height,
    this.description = '',
  });

  static const provider = 'tenor';

  final String id;
  final String url;
  final String previewUrl;
  final int width;
  final int height;

  /// Tenor's text for it, used as the accessibility label.
  final String description;

  double get aspectRatio => height == 0 ? 1 : width / height;

  /// Only https files on Tenor's media hosts (matches the rules in firestore.rules).
  static final _host = RegExp(r'^https://(media|media1|c)\.tenor\.com/\S+$');
  static bool isTenorUrl(String? url) => url != null && url.length <= 500 && _host.hasMatch(url);

  /// The `gif` map of a message.
  Map<String, dynamic> toMessageMap() => {
        'url': url,
        'previewUrl': previewUrl,
        'w': width,
        'h': height,
        'provider': provider,
        if (id.isNotEmpty) 'id': id,
      };

  /// From a message's `gif` map; null when it is not a Tenor GIF we may load.
  static Gif? fromMessageMap(Map<String, dynamic>? m) {
    if (m == null) return null;
    final url = m['url'];
    final preview = m['previewUrl'];
    if (url is! String || preview is! String || !isTenorUrl(url) || !isTenorUrl(preview)) return null;
    final w = m['w'] is num ? (m['w'] as num).toInt() : 0;
    final h = m['h'] is num ? (m['h'] as num).toInt() : 0;
    if (w <= 0 || h <= 0) return null;
    return Gif(id: m['id'] is String ? m['id'] as String : '', url: url, previewUrl: preview, width: w, height: h);
  }

  /// One result of Tenor's v2 `featured` / `search` answer, or null when it
  /// has no usable video or preview.
  static Gif? fromTenor(Object? json) {
    if (json is! Map) return null;
    final formats = json['media_formats'];
    if (formats is! Map) return null;
    Map<dynamic, dynamic>? format(String name) => formats[name] is Map ? formats[name] as Map : null;
    final video = format('mp4') ?? format('tinymp4');
    final preview = format('tinygif') ?? format('nanogif') ?? format('gif');
    final url = video?['url'];
    final previewUrl = preview?['url'];
    if (url is! String || previewUrl is! String || !isTenorUrl(url) || !isTenorUrl(previewUrl)) return null;
    final dims = video?['dims'];
    final w = dims is List && dims.length >= 2 && dims[0] is num ? (dims[0] as num).toInt() : 0;
    final h = dims is List && dims.length >= 2 && dims[1] is num ? (dims[1] as num).toInt() : 0;
    if (w <= 0 || h <= 0 || w > 4096 || h > 4096) return null;
    final id = json['id'];
    return Gif(
      id: id is String ? id : (id is num ? '$id' : ''),
      url: url,
      previewUrl: previewUrl,
      width: w,
      height: h,
      description: json['content_description'] is String ? json['content_description'] as String : '',
    );
  }
}

/// One page of results and the token for the next (null at the end).
class GifPage {
  const GifPage({required this.items, this.next});
  final List<Gif> items;
  final String? next;
}
