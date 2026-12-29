import 'package:cloud_firestore/cloud_firestore.dart';
import 'sticker_packs.dart';

/// One sticker in a person's collection (users/{uid}/stickers/{id}) or in a
/// message (the `sticker` map). The file lives at stickers/{uid}/{id}.{ext}.
///
/// A video sticker is a muted clip of at most [maxVideoSeconds]. When the
/// clip could not be cut on this device, the whole upload is kept and only
/// [startMs]..[endMs] of it is played.
class Sticker {
  const Sticker({
    required this.id,
    required this.path,
    required this.isVideo,
    this.width = 512,
    this.height = 512,
    this.startMs,
    this.endMs,
    this.createdAt,
    this.pack,
  });

  /// A built-in pack sticker (see sticker_packs.dart): drawn on each phone
  /// from `{pack, id}`, with no file in Storage.
  const Sticker.fromPack(String this.pack, this.id)
      : path = '',
        isVideo = false,
        width = 512,
        height = 512,
        startMs = null,
        endMs = null,
        createdAt = null;

  static const maxVideoSeconds = 5;

  final String id;
  final String path;
  final bool isVideo;
  final int width;
  final int height;
  final int? startMs;
  final int? endMs;
  final DateTime? createdAt;

  /// Pack id for a built-in sticker, else null.
  final String? pack;

  /// The playing window of a video sticker, or null to play it all.
  Duration? get windowStart => startMs == null ? null : Duration(milliseconds: startMs!);
  Duration? get windowEnd => endMs == null ? null : Duration(milliseconds: endMs!);

  /// The users/{uid}/stickers document (the rules check these keys).
  Map<String, dynamic> toDoc() => {
        'path': path,
        'kind': isVideo ? 'video' : 'image',
        'width': width,
        'height': height,
        'startMs': ?startMs,
        'endMs': ?endMs,
        'createdAt': FieldValue.serverTimestamp(),
      };

  /// The `sticker` map of a message.
  Map<String, dynamic> toMessageMap() => pack != null
      ? {'pack': pack, 'id': id}
      : {
        'path': path,
        'kind': isVideo ? 'video' : 'image',
        'w': width,
        'h': height,
        'startMs': ?startMs,
        'endMs': ?endMs,
      };

  static Sticker fromDoc(String id, Map<String, dynamic> m) => Sticker(
        id: id,
        path: m['path'] as String? ?? '',
        isVideo: m['kind'] == 'video',
        width: _int(m['width']) ?? 512,
        height: _int(m['height']) ?? 512,
        startMs: _int(m['startMs']),
        endMs: _int(m['endMs']),
        createdAt: m['createdAt'] is Timestamp ? (m['createdAt'] as Timestamp).toDate() : null,
      );

  /// A sticker from a message; null when the map is not a usable sticker.
  static Sticker? fromMessageMap(Map<String, dynamic>? m) {
    final path = m?['path'];
    // A built-in pack sticker carries no file.
    if (m != null && m['pack'] is String && m['id'] is String) {
      return StickerPack.find(m['pack'] as String, m['id'] as String) == null ? null : Sticker.fromPack(m['pack'] as String, m['id'] as String);
    }
    if (m == null || path is! String || path.isEmpty) return null;
    return Sticker(
      id: path.split('/').last.split('.').first,
      path: path,
      isVideo: m['kind'] == 'video',
      width: _int(m['w']) ?? 512,
      height: _int(m['h']) ?? 512,
      startMs: _int(m['startMs']),
      endMs: _int(m['endMs']),
    );
  }

  static int? _int(Object? v) => v is num ? v.toInt() : null;
}
