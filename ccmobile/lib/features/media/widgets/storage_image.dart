import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart' show FileInfo;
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
      // No link (the file was removed from the server, e.g. a message
      // older than 72 hours in a chat kept on this phone): the copy
      // downloaded earlier, if there is one.
      _ when url.hasError => _KeptImage(
          path: path,
          fit: fit,
          width: width,
          height: height,
          placeholder: placeholder,
        ),
      _ => placeholder,
    };
    return borderRadius == null ? child : ClipRRect(borderRadius: borderRadius!, child: child);
  }
}

/// A photo from the image cache by its storage path, without a link.
class _KeptImage extends StatelessWidget {
  const _KeptImage({required this.path, required this.fit, required this.placeholder, this.width, this.height});
  final String path;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget placeholder;

  static final _files = <String, Future<FileInfo?>>{};

  @override
  Widget build(BuildContext context) => FutureBuilder<FileInfo?>(
        future: _files[path] ??= appImageCache.getFileFromCache(path).catchError((_) => null),
        builder: (_, snap) {
          final f = snap.data?.file;
          if (f == null) return placeholder;
          return Image.file(f, width: width, height: height, fit: fit, gaplessPlayback: true,
              errorBuilder: (_, _, _) => placeholder);
        },
      );
}
