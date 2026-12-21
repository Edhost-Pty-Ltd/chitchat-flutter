import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/widgets/storage_image.dart';
import '../data/status_media_cache.dart';
import '../domain/status_models.dart';

/// The picture of a video status: the poster's thumbnail, else a frame made
/// on this phone from the downloaded video, else a dark tile while it loads.
class StatusVideoThumb extends ConsumerWidget {
  const StatusVideoThumb({super.key, required this.item, this.fit = BoxFit.cover, this.width, this.height});
  final StatusItem item;
  final BoxFit fit;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thumb = item.thumbPath;
    if (thumb != null) return StorageImage(thumb, fit: fit, width: width, height: height);
    final media = item.mediaPath;
    final local = media == null ? null : ref.watch(statusVideoThumbProvider(media)).value;
    if (local != null) {
      return Image.file(local, fit: fit, width: width, height: height, gaplessPlayback: true);
    }
    return SizedBox(width: width, height: height, child: const ColoredBox(color: Color(0xFF1C1C1E)));
  }
}
