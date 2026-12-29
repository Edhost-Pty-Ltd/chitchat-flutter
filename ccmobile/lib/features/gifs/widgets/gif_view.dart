import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../domain/gif.dart';

/// A GIF in a chat: Tenor's looping clip, muted, with the small GIF shown
/// until the clip is ready (or when it cannot play). No bubble around it.
class GifView extends StatefulWidget {
  const GifView({super.key, required this.gif, this.width = 220, this.badge = true, this.radius = 14});
  final Gif gif;
  final double width;

  /// The small "GIF" label in the corner.
  final bool badge;
  final double radius;

  @override
  State<GifView> createState() => _GifViewState();
}

class _GifViewState extends State<GifView> {
  VideoPlayerController? _c;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    final c = VideoPlayerController.networkUrl(
      Uri.parse(widget.gif.url),
      // A GIF must never interrupt a voice note, music or a call.
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _c = c;
    try {
      await c.initialize();
      await c.setVolume(0);
      await c.setLooping(true);
      await c.play();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      // The preview picture stays.
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.gif;
    final height = widget.width / g.aspectRatio;
    final c = _c;
    return Semantics(
      image: true,
      label: g.description.isEmpty ? 'GIF' : 'GIF: ${g.description}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: SizedBox(
          width: widget.width,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
              if (!_ready || c == null)
                CachedNetworkImage(
                  imageUrl: g.previewUrl,
                  fit: BoxFit.cover,
                  fadeInDuration: const Duration(milliseconds: 120),
                  errorWidget: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined)),
                )
              else
                FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
                ),
              if (widget.badge)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(6)),
                    child: const Text('GIF', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.4)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a GIF full size over the chat.
Future<void> showGifFull(BuildContext context, Gif gif) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.88),
    builder: (ctx) {
      final size = MediaQuery.sizeOf(ctx);
      final width = size.width.clamp(0, 720).toDouble() - 32;
      final fit = width / gif.aspectRatio > size.height * 0.8 ? size.height * 0.8 * gif.aspectRatio : width;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(ctx).pop(),
        child: Center(child: GifView(gif: gif, width: fit, radius: 12)),
      );
    },
  );
}
