import '../../../core/utils/firestore_parsing.dart';

/// Stickers a viewer can use: vote, answer, open a link or a place. They
/// are stored on the status (`interactives`) and drawn by the viewer; the
/// picture stickers (emoji, my stickers, GIFs) are burned into the image.
enum StatusStickerKind { poll, question, link, location }

/// One interactive sticker. [x] and [y] are the top-left corner as a
/// fraction of the picture, [w] its width as a fraction of the picture
/// width (so it looks the same on every screen), [a] the picture's
/// width / height (null: the whole screen, as on text statuses).
class StatusSticker {
  const StatusSticker({
    required this.id,
    required this.kind,
    this.text = '',
    this.options = const [],
    this.url,
    this.lat,
    this.lng,
    this.address,
    this.x = 0.15,
    this.y = 0.55,
    this.w = 0.7,
    this.rotation = 0,
    this.aspect,
  });

  final String id;
  final StatusStickerKind kind;

  /// Poll question, question prompt, link label or place name.
  final String text;
  final List<String> options;
  final String? url;
  final double? lat;
  final double? lng;
  final String? address;
  final double x;
  final double y;
  final double w;
  final double rotation;
  final double? aspect;

  static const maxPollOptions = 4;
  static const maxPerStatus = 6;

  StatusSticker placed({required double x, required double y, required double w, required double rotation, double? aspect}) => StatusSticker(
        id: id,
        kind: kind,
        text: text,
        options: options,
        url: url,
        lat: lat,
        lng: lng,
        address: address,
        x: x,
        y: y,
        w: w,
        rotation: rotation,
        aspect: aspect,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind.name,
        if (text.isNotEmpty) 'text': text,
        if (options.isNotEmpty) 'options': options,
        'url': ?url,
        'lat': ?lat,
        'lng': ?lng,
        'address': ?address,
        'x': x,
        'y': y,
        'w': w,
        'r': rotation,
        'a': ?aspect,
      };

  static StatusSticker? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final kind = StatusStickerKind.values.where((k) => k.name == raw['kind']).firstOrNull;
    final id = readString(raw['id']);
    if (kind == null || id == null || id.isEmpty) return null;
    double d(Object? v, double fallback) => v is num && v.isFinite ? v.toDouble() : fallback;
    return StatusSticker(
      id: id,
      kind: kind,
      text: readString(raw['text']) ?? '',
      options: readStringList(raw['options']).take(maxPollOptions).toList(),
      url: readString(raw['url']),
      lat: raw['lat'] is num ? (raw['lat'] as num).toDouble() : null,
      lng: raw['lng'] is num ? (raw['lng'] as num).toDouble() : null,
      address: readString(raw['address']),
      x: d(raw['x'], 0.15).clamp(-0.5, 1.5),
      y: d(raw['y'], 0.55).clamp(-0.5, 1.5),
      w: d(raw['w'], 0.7).clamp(0.2, 1.5),
      rotation: d(raw['r'], 0),
      aspect: raw['a'] is num && (raw['a'] as num) > 0 ? (raw['a'] as num).toDouble() : null,
    );
  }

  static List<StatusSticker> parseList(Object? raw) =>
      raw is List ? [for (final e in raw) ?tryParse(e)] : const [];
}

/// Poll results for one sticker: votes per option.
class PollTally {
  const PollTally(this.counts);
  final List<int> counts;

  int get total => counts.fold(0, (a, b) => a + b);

  /// 0..1 share of option [i] (0 while nobody has voted).
  double share(int i) => total == 0 || i >= counts.length ? 0 : counts[i] / total;

  /// Whole-number percentages that add up to 100 (largest remainder).
  List<int> percents() {
    if (total == 0) return List.filled(counts.length, 0);
    final raw = [for (final c in counts) c * 100 / total];
    final floors = [for (final r in raw) r.floor()];
    var left = 100 - floors.fold(0, (a, b) => a + b);
    final order = List.generate(raw.length, (i) => i)..sort((a, b) => (raw[b] - floors[b]).compareTo(raw[a] - floors[a]));
    for (final i in order) {
      if (left <= 0) break;
      floors[i]++;
      left--;
    }
    return floors;
  }

  /// `pollCounts.{stickerId}` from the status doc: {"0": 3, "1": 5}.
  static PollTally fromField(Object? raw, int options) {
    final counts = List<int>.filled(options, 0);
    if (raw is Map) {
      for (final e in raw.entries) {
        final i = int.tryParse('${e.key}');
        if (i != null && i >= 0 && i < options && e.value is num) counts[i] = (e.value as num).toInt().clamp(0, 1 << 30);
      }
    }
    return PollTally(counts);
  }

  /// Counts with my own vote added (shown at once, before the server's count arrives).
  PollTally withVote(int option) {
    if (option < 0 || option >= counts.length) return this;
    final next = [...counts];
    next[option]++;
    return PollTally(next);
  }
}

/// A web address a viewer can open: https:// is added when missing, and
/// only http(s) addresses with a host are accepted. Null when not a link.
String? normalizeStatusLink(String input) {
  var t = input.trim();
  if (t.isEmpty || t.length > 500 || t.contains(RegExp(r'\s'))) return null;
  if (!RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false).hasMatch(t)) t = 'https://$t';
  final uri = Uri.tryParse(t);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || !uri.host.contains('.')) return null;
  return uri.toString();
}

/// The short text on a link chip: the host without "www.".
String statusLinkHost(String url) {
  final host = Uri.tryParse(url)?.host ?? url;
  return host.startsWith('www.') ? host.substring(4) : host;
}

/// What the Insights sheet and the "last 7 days" totals add up.
class StatusStats {
  const StatusStats({this.views = 0, this.reactions = 0, this.replies = 0, this.linkTaps = 0, this.votes = 0, this.answers = 0});

  final int views;
  final int reactions;
  final int replies;
  final int linkTaps;
  final int votes;
  final int answers;

  static const zero = StatusStats();

  StatusStats operator +(StatusStats o) => StatusStats(
        views: views + o.views,
        reactions: reactions + o.reactions,
        replies: replies + o.replies,
        linkTaps: linkTaps + o.linkTaps,
        votes: votes + o.votes,
        answers: answers + o.answers,
      );

  /// People who interacted: everything except views.
  int get interactions => reactions + replies + linkTaps + votes + answers;

  static StatusStats fromMap(Object? raw) {
    if (raw is! Map) return zero;
    int n(String k) => raw[k] is num ? (raw[k] as num).toInt().clamp(0, 1 << 30) : 0;
    return StatusStats(
      views: n('views'),
      reactions: n('reactions'),
      replies: n('replies'),
      linkTaps: n('linkTaps'),
      votes: n('votes'),
      answers: n('answers'),
    );
  }

  /// Unique viewers / audience size, 0..1 (0 when the audience is empty).
  static double reach(int views, int audience) => audience <= 0 ? 0 : (views / audience).clamp(0.0, 1.0);
}
