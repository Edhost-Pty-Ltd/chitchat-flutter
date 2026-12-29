import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/media/widgets/storage_image.dart';
import '../data_saver/data_saver.dart';
import '../data_saver/usage_meter.dart';
import '../storage/app_image_cache.dart';
import '../storage/chat_media_cache.dart';
import '../storage/media_service.dart';
import 'download_placeholder.dart';
import '../theme/app_spacing.dart';
import '../utils/formatters.dart';

/// Media preview tile for chat bubbles, status lists and archives: the image
/// (or a video poster frame) with a play overlay and duration badge.
class MediaThumbnail extends ConsumerStatefulWidget {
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
    this.autoGate = false,
    this.sizeBytes,
  });

  /// Obey the auto-download choices (Settings > Storage and data): media I
  /// receive waits for a tap when it may not download on this network.
  /// Media I sent is always shown.
  final bool autoGate;

  /// Size of the media, shown on the "tap to download" tile.
  final int? sizeBytes;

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
  ConsumerState<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends ConsumerState<MediaThumbnail> {
  /// Paths already counted as "not downloaded" this session.
  static final _counted = <String>{};

  /// Show the real picture (false: the tap-to-download tile).
  late bool _show;
  bool _forced = false;

  String get _shown => widget.thumbPath ?? widget.path;

  /// May this tile load by itself on this network? A video's poster is small:
  /// it shows unless the master switch is on and this is not Wi-Fi. A photo
  /// follows the Photos choice.
  bool get _allowed {
    final saver = DataSaver.instance;
    return widget.isVideo ? !(saver.ultra && saver.network != NetworkKind.wifi) : saver.autoDownload(MediaKind.photo);
  }

  @override
  void initState() {
    super.initState();
    _decide();
  }

  @override
  void didUpdateWidget(covariant MediaThumbnail old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _decide();
  }

  void _decide() {
    // Decided before the first frame, so nothing starts downloading that
    // should wait: allowed tiles show at once, the rest start as the tile.
    _show = !widget.autoGate || _allowed;
    if (!widget.autoGate) return;
    if (widget.isVideo && DataSaver.instance.autoDownload(MediaKind.video) && (widget.sizeBytes ?? 0) > 0) {
      final media = ref.read(mediaServiceProvider);
      // The Videos choice allows it here: fetch it now, so it opens at once.
      unawaited(ChatMediaCache.instance.fetch(widget.path, () => media.url(widget.path)));
    }
    if (!_show) unawaited(_checkCached());
  }

  /// What is on the phone already costs no data: show it.
  Future<void> _checkCached() async {
    var cached = false;
    try {
      cached = (await appImageCache.getFileFromCache(_shown)) != null;
    } catch (_) {}
    if (!mounted) return;
    if (cached) {
      setState(() => _show = true);
    } else if (_counted.add(widget.path)) {
      UsageMeter.instance.recordDownloadSkipped(widget.sizeBytes ?? 0);
    }
  }

  void _download() {
    // Fetched after all: no longer counted as data saved.
    if (_counted.remove(widget.path)) UsageMeter.instance.undoDownloadSkipped(widget.sizeBytes ?? 0);
    setState(() => _forced = true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = widget.width;
    final height = widget.height;
    final isVideo = widget.isVideo;
    final thumbPath = widget.thumbPath;
    final path = widget.path;
    final durationMs = widget.durationMs;
    final radius = widget.borderRadius ?? BorderRadius.circular(Radii.bubble - 4);
    if (widget.autoGate && !_show && !_forced) {
      final tile = DownloadPlaceholder(
        bytes: widget.sizeBytes,
        width: width,
        height: height,
        isVideo: isVideo,
        // A video tile lets the bubble open it (that is the download).
        onTap: isVideo ? null : _download,
      );
      return ClipRRect(borderRadius: radius, child: SizedBox(width: width, height: height, child: tile));
    }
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
        if (isVideo && durationMs != null && durationMs > 0)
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
                durationLabel(Duration(milliseconds: durationMs)),
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ),
      ],
    );

    final clipped = ClipRRect(borderRadius: radius, child: SizedBox(width: width, height: height, child: body));
    return widget.onTap == null
        ? clipped
        : GestureDetector(onTap: widget.onTap, child: clipped);
  }
}
