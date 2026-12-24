import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/storage/media_service.dart';
import '../../../core/storage/app_image_cache.dart';

/// Image from a Storage path with cache, placeholder and error state.
class StorageImage extends ConsumerWidget {
  const StorageImage(this.path, {super.key, this.fit = BoxFit.cover, this.width, this.height, this.borderRadius});
  final String path;
  final BoxFit fit;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(storageUrlProvider(path));
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: width,
      height: height,
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: url.isLoading
          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
          : Icon(Icons.broken_image_outlined, color: scheme.onSurfaceVariant),
    );
    final child = switch (url.value) {
      final String u => CachedNetworkImage(
          imageUrl: u,
          cacheKey: path,
          cacheManager: appImageCache,
          width: width,
          height: height,
          fit: fit,
          fadeInDuration: const Duration(milliseconds: 150),
          placeholder: (_, _) => placeholder,
          errorWidget: (_, _, _) => placeholder,
        ),
      _ => placeholder,
    };
    return borderRadius == null ? child : ClipRRect(borderRadius: borderRadius!, child: child);
  }
}
