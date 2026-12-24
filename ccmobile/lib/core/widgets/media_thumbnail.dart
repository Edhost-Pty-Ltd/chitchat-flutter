import 'package:material_ui/material_ui.dart';

import '../../features/media/widgets/storage_image.dart';
import '../theme/app_spacing.dart';
import '../utils/formatters.dart';

/// Media preview tile for chat bubbles, status lists and archives: the image
/// (or a video poster frame) with a play overlay and duration badge.
class MediaThumbnail extends StatelessWidget {
  const MediaThumbnail({
    super.key,
    required this.path,
    this.thumbPath,
    this.isVideo = false,
    this.durationMs,
    this.width = 240,
    this.height = 240,
    this.borderRadius,
    this.onTap,
  });

  /// Storage path of the media itself.
  final String path;

  /// Poster frame for videos, when the sender uploaded one.
  final String? thumbPath;
  final bool isVideo;
  final int? durationMs;
  final double width;
  final double height;
  final BorderRadius? borderRadius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = borderRadius ?? BorderRadius.circular(Radii.bubble - 4);
    final image = thumbPath != null || !isVideo
        ? StorageImage(
            thumbPath ?? path,
            width: width,
            height: height,
            fit: BoxFit.cover,
          )
        : Container(
            width: width,
            height: height,
            color: Colors.black87,
            alignment: Alignment.center,
            child: Icon(
              Icons.videocam_rounded,
              size: 44,
              color: scheme.onSurfaceVariant,
            ),
          );

    final body = Stack(
      fit: StackFit.expand,
      children: [
        image,
        if (isVideo)
          const Center(
            child: Icon(
              Icons.play_circle_fill_rounded,
              size: 54,
              color: Colors.white,
              shadows: [Shadow(blurRadius: 8, color: Colors.black54)],
            ),
          ),
        if (isVideo && durationMs != null && durationMs! > 0)
          Positioned(
            right: Gap.sm,
            bottom: Gap.sm,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                durationLabel(Duration(milliseconds: durationMs!)),
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ),
      ],
    );

    final clipped = ClipRRect(borderRadius: radius, child: SizedBox(width: width, height: height, child: body));
    return onTap == null
        ? clipped
        : GestureDetector(onTap: onTap, child: clipped);
  }
}
