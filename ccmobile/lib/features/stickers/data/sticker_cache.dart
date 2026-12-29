import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/media_service.dart';
import '../domain/sticker.dart';

/// Signed-URL + Flutter image cache warmer for stickers.
///
/// When the panel opens we warm up the first 20 stickers so they appear
/// instantly instead of loading one by one. Already-warmed stickers are
/// skipped on subsequent opens.
class StickerCache {
  StickerCache(this._media);
  final MediaService _media;

  final _warmed = <String>{};

  /// Warm a single sticker: resolve its signed URL then push into Flutter's
  /// image cache. Safe to call multiple times; already-warmed ones are skipped.
  Future<void> warm(Sticker sticker, BuildContext context) async {
    if (_warmed.contains(sticker.id) || sticker.isVideo) return;
    try {
      final u = await _media.url(sticker.path);
      if (!context.mounted) return;
      await precacheImage(
        CachedNetworkImageProvider(u, cacheKey: sticker.path),
        context,
      );
      _warmed.add(sticker.id);
    } catch (_) {
      // Never crash the caller; the image will load normally on first display.
    }
  }

  /// Warm the first [limit] non-video stickers from [stickers] in order.
  Future<void> warmBatch(
    List<Sticker> stickers,
    BuildContext context, {
    int limit = 20,
  }) async {
    for (final s in stickers.take(limit)) {
      if (!context.mounted) return;
      await warm(s, context);
    }
  }

  /// Drop the in-memory set so the next open re-warms (e.g. after sign-out).
  void clear() => _warmed.clear();
}

final stickerCacheProvider = Provider<StickerCache>(
  (ref) => StickerCache(ref.watch(mediaServiceProvider)),
);
