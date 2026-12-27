import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;

import '../../../core/storage/app_image_cache.dart';
import '../../../core/storage/media_service.dart';
import '../domain/status_models.dart';
import 'status_media_cache.dart';

/// Longest side of the picture kept on a status reply.
const _edge = 160;

/// Largest base64 picture stored on a reply message (Firestore docs are 1 MiB).
const _maxChars = 24 * 1024;

/// A small JPEG (base64) of a photo or video status, stored on the reply
/// message as `statusReply.thumb`. The status itself is gone after 24 hours
/// (and only its viewers may read its files), so the reply carries its own
/// picture: both people always see which status it answered.
///
/// Null for text and voice statuses, on the web, or if no picture is at hand.
Future<String?> statusReplyThumb(
  StatusItem s, {
  required StatusMediaCache cache,
  required MediaService media,
}) async {
  if (kIsWeb || s.mediaPath == null) return null;
  if (s.type != StatusType.image && !s.isVideo) return null;
  try {
    final source = await _source(s, cache, media);
    if (source == null) return null;
    final small = await media.compressImage(source, maxEdge: _edge, quality: 60);
    final b64 = base64Encode(await small.readAsBytes());
    if (!identical(small, source)) unawaited(small.delete().then((_) {}, onError: (_) {}));
    return b64.length <= _maxChars ? b64 : null;
  } catch (e) {
    debugPrint('[status] reply thumb failed: $e');
    return null;
  }
}

/// A picture of the status on the phone: the photo, the video's thumbnail,
/// or a frame of the downloaded video.
Future<File?> _source(StatusItem s, StatusMediaCache cache, MediaService media) async {
  Future<File?> image(String path) async {
    final cached = await appImageCache.getFileFromCache(path);
    if (cached != null) return cached.file;
    return appImageCache.getSingleFile(await media.url(path), key: path);
  }

  if (s.type == StatusType.image) {
    return await cache.cached(s.mediaPath!) ?? await image(s.mediaPath!);
  }
  if (s.thumbPath != null) return image(s.thumbPath!);
  return cache.videoThumb(s.mediaPath!);
}

/// [StatusItem.toReply] plus the picture, when there is one.
Map<String, dynamic> statusReplyWith(StatusItem s, String? thumb) => {
      ...s.toReply(),
      'thumb': ?thumb,
    };
