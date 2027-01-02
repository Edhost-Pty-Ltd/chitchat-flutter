import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/app_image_cache.dart';
import '../../../core/storage/media_service.dart';
import '../domain/sticker.dart';

/// Pre-warms stickers into the persistent image cache (Application Support,
/// same cache that StorageImage and Avatar use) so they appear instantly
/// when the sticker panel opens.
class StickerCache {
  StickerCache(this._media);
  final MediaService _media;

  final _warmed = <String>{};

  /// Warm one image sticker. Video stickers are skipped (they stream anyway).
  /// Safe to call multiple times — already-warmed paths are no-ops.
  Future<void> warm(Sticker sticker, BuildContext context) async {
    if (_warmed.contains(sticker.id) || sticker.isVideo || sticker.pack != null) {
      return;
    }
    try {
      final u = await _media.url(sticker.path);
      if (!context.mounted) return;
      // Key by URL (not storage path) to match what StickerView now uses,
      // so warm hits are reused by CachedNetworkImage.
      await precacheImage(
        CachedNetworkImageProvider(u, cacheManager: appImageCache),
        context,
        onError: (e, _) {
          _media.forgetUrl(sticker.path);
        },
      );
      _warmed.add(sticker.id);
    } catch (_) {
      // Never block the caller; image loads normally on first display.
    }
  }

  /// Warm the first [limit] image stickers in order.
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

  void clear() => _warmed.clear();
}

final stickerCacheProvider = Provider<StickerCache>(
  (ref) => StickerCache(ref.watch(mediaServiceProvider)),
);
