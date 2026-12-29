import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../../core/storage/media_service.dart';
import '../domain/sticker.dart';
import 'pack_sticker_view.dart';

/// Signed-URL cache: once a Storage URL is resolved it stays valid for 1 hour.
/// Storing it here avoids a round-trip every time the widget rebuilds.
final _urlCache = <String, String>{};

/// A sticker as a picture, or as a silent clip that loops over its chosen
/// window. No background: the sticker's own transparency shows through.
///
/// [animate] false keeps a video sticker on its first frame (the picker grid,
/// so a long list does not decode dozens of clips at once).
class StickerView extends ConsumerWidget {
  const StickerView({
    super.key,
    required this.sticker,
    this.size = 160,
    this.animate = true,
  });

  final Sticker sticker;
  final double size;
  final bool animate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (sticker.pack != null) {
      return PackStickerView(pack: sticker.pack!, id: sticker.id, size: size);
    }

    // Check in-memory cache first so pack sticker grids don't fire 50 reads.
    final cached = _urlCache[sticker.path];
    if (cached != null) {
      return _StickerContent(
        url: cached,
        sticker: sticker,
        size: size,
        animate: animate,
      );
    }

    final url = ref.watch(storageUrlProvider(sticker.path));
    return url.when(
      data: (u) {
        if (u == null) return _Placeholder(size: size);
        // Warm the in-memory cache.
        _urlCache[sticker.path] = u;
        return _StickerContent(
          url: u,
          sticker: sticker,
          size: size,
          animate: animate,
        );
      },
      loading: () => SizedBox(width: size, height: size),
      error: (_, _) => _Placeholder(size: size),
    );
  }
}

class _StickerContent extends StatelessWidget {
  const _StickerContent({
    required this.url,
    required this.sticker,
    required this.size,
    required this.animate,
  });
  final String url;
  final Sticker sticker;
  final double size;
  final bool animate;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: sticker.isVideo
        ? _StickerClip(url: url, sticker: sticker, animate: animate)
        : CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.contain,
            fadeInDuration: const Duration(milliseconds: 100),
            memCacheWidth: (size * 2).round(), // cap memory footprint
            // Warm Flutter's image cache explicitly.
            cacheKey: sticker.path,
            placeholder: (_, _) => const SizedBox.shrink(),
            errorWidget: (_, _, _) => _Placeholder(size: size),
          ),
  );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Center(
      child: Icon(
        Icons.sticky_note_2_outlined,
        size: size * 0.3,
        color: Theme.of(context).colorScheme.outline,
      ),
    ),
  );
}

class _StickerClip extends StatefulWidget {
  const _StickerClip({
    required this.url,
    required this.sticker,
    required this.animate,
  });
  final String url;
  final Sticker sticker;
  final bool animate;

  @override
  State<_StickerClip> createState() => _StickerClipState();
}

class _StickerClipState extends State<_StickerClip> {
  VideoPlayerController? _c;
  bool _ready = false;
  Duration _start = Duration.zero;
  Duration? _end;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    final c = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _c = c;
    try {
      await c.initialize();
      // Stickers are always silent.
      await c.setVolume(0);
      _start = widget.sticker.windowStart ?? Duration.zero;
      _end = widget.sticker.windowEnd;
      if (_end != null && _end! > c.value.duration) _end = c.value.duration;
      await c.setLooping(_start == Duration.zero && _end == null);
      if (_start > Duration.zero) await c.seekTo(_start);
      c.addListener(_onTick);
      if (widget.animate) await c.play();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      // Sticker stays blank rather than crashing.
    }
  }

  void _onTick() {
    final c = _c;
    final end = _end;
    if (c == null || end == null || !c.value.isPlaying) return;
    if (c.value.position >= end) unawaited(c.seekTo(_start));
  }

  @override
  void didUpdateWidget(_StickerClip old) {
    super.didUpdateWidget(old);
    final c = _c;
    if (c == null || !_ready || old.animate == widget.animate) return;
    widget.animate ? c.play() : c.pause();
  }

  @override
  void dispose() {
    _c?.removeListener(_onTick);
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (!_ready || c == null) return const SizedBox.shrink();
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: c.value.size.width,
        height: c.value.size.height,
        child: VideoPlayer(c),
      ),
    );
  }
}
