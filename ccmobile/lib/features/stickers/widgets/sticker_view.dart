import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../../core/storage/app_image_cache.dart';
import '../../../core/storage/media_service.dart';
import '../domain/sticker.dart';
import 'pack_sticker_view.dart';

/// A sticker: image or looping video with a speaker toggle.
///
/// [animate] = false (default): images render instantly from cache; video
/// stickers show a placeholder icon. Use this in lists and grids.
///
/// [animate] = true: video stickers play silently until the user taps the
/// speaker button, then play with sound. Use this in previews and chat.
class StickerView extends ConsumerStatefulWidget {
  const StickerView({
    super.key,
    required this.sticker,
    this.size = 160,
    this.animate = false,
  });

  final Sticker sticker;
  final double size;
  final bool animate;

  @override
  ConsumerState<StickerView> createState() => _StickerViewState();
}

class _StickerViewState extends ConsumerState<StickerView> {
  /// Set to true after an image load failure so we invalidate the URL
  /// provider and retry with a fresh download URL on the next build.
  bool _retrying = false;

  void _onImageError() {
    if (_retrying) return;
    _retrying = true;
    // Drop the URL from MediaService's caches so the next build fetches a
    // fresh one from Firebase Storage, which gives a new URL and therefore
    // a new cache key — the old stale entry is simply never hit again.
    ref.read(mediaServiceProvider).forgetUrl(widget.sticker.path);
    ref.invalidate(storageUrlProvider(widget.sticker.path));
  }

  @override
  void didUpdateWidget(StickerView old) {
    super.didUpdateWidget(old);
    // Different sticker: allow one retry for the new path too.
    if (old.sticker.path != widget.sticker.path) _retrying = false;
  }

  @override
  Widget build(BuildContext context) {
    // Built-in pack stickers are drawn locally — no Storage fetch needed.
    if (widget.sticker.pack != null) {
      return PackStickerView(
        pack: widget.sticker.pack!,
        id: widget.sticker.id,
        size: widget.size,
      );
    }

    if (widget.sticker.path.isEmpty) {
      debugPrint('[StickerView] empty path for sticker ${widget.sticker.id}');
      return _Placeholder(size: widget.size);
    }

    final urlAsync = ref.watch(storageUrlProvider(widget.sticker.path));

    return urlAsync.when(
      data: (url) {
        if (url == null || url.isEmpty) {
          debugPrint(
            '[StickerView] null/empty URL for path: ${widget.sticker.path}',
          );
          return _Placeholder(size: widget.size);
        }
        return _StickerContent(
          url: url,
          sticker: widget.sticker,
          size: widget.size,
          animate: widget.animate,
          onImageError: _onImageError,
        );
      },
      loading: () => _Shimmer(size: widget.size),
      error: (e, _) {
        debugPrint('[StickerView] URL error for ${widget.sticker.path}: $e');
        return _Placeholder(size: widget.size);
      },
    );
  }
}

// ── Content ───────────────────────────────────────────────────────────────────

class _StickerContent extends StatelessWidget {
  const _StickerContent({
    required this.url,
    required this.sticker,
    required this.size,
    required this.animate,
    required this.onImageError,
  });
  final String url;
  final Sticker sticker;
  final double size;
  final bool animate;
  final VoidCallback onImageError;

  @override
  Widget build(BuildContext context) {
    if (sticker.isVideo) {
      return SizedBox(
        width: size,
        height: size,
        child: _StickerClip(url: url, sticker: sticker, animate: animate),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: CachedNetworkImage(
        imageUrl: url,
        // Use appImageCache but key by URL (not storage path) so a new
        // Firebase Storage download URL always fetches a fresh image.
        // Keying by path caused blank stickers: the cache served a year-old
        // file even after the Storage token changed.
        cacheManager: appImageCache,
        fit: BoxFit.contain,
        fadeInDuration: const Duration(milliseconds: 150),
        memCacheWidth: (size * 2).round(),
        placeholder: (_, _) => _Shimmer(size: size),
        errorWidget: (_, url, err) {
          debugPrint('[StickerView] image error $url: $err');
          onImageError();
          return _Placeholder(size: size);
        },
      ),
    );
  }
}

// ── Loading shimmer ───────────────────────────────────────────────────────────

class _Shimmer extends StatefulWidget {
  const _Shimmer({required this.size});
  final double size;

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? const Color(0xFF2A2D35) : const Color(0xFFE0E0E0);
    final hi = dark ? const Color(0xFF3D4150) : const Color(0xFFF5F5F5);
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) => Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: Color.lerp(base, hi, _ctrl.value),
        ),
      ),
    );
  }
}

// ── Error / empty placeholder ─────────────────────────────────────────────────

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
        size: size * 0.35,
        color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.5),
      ),
    ),
  );
}

// ── Video clip ────────────────────────────────────────────────────────────────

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
  bool _initiated = false;
  bool _soundOn = false; // muted by default; user taps speaker to unmute

  @override
  void initState() {
    super.initState();
    if (widget.animate) _initController();
  }

  @override
  void didUpdateWidget(_StickerClip old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_initiated) {
      _initController();
    } else if (_c != null && _ready) {
      widget.animate ? _c!.play() : _c!.pause();
    }
  }

  Future<void> _initController() async {
    _initiated = true;
    final c = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _c = c;
    try {
      await c.initialize();
      await c.setVolume(0); // starts muted
      _start = widget.sticker.windowStart ?? Duration.zero;
      _end = widget.sticker.windowEnd;
      if (_end != null && _end! > c.value.duration) _end = c.value.duration;
      await c.setLooping(_start == Duration.zero && _end == null);
      if (_start > Duration.zero) await c.seekTo(_start);
      c.addListener(_onTick);
      if (widget.animate) await c.play();
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      debugPrint('[StickerClip] init error: $e');
    }
  }

  void _onTick() {
    final c = _c;
    final end = _end;
    if (c == null || end == null || !c.value.isPlaying) return;
    if (c.value.position >= end) unawaited(c.seekTo(_start));
  }

  Future<void> _toggleSound() async {
    final c = _c;
    if (c == null) return;
    final next = !_soundOn;
    await c.setVolume(next ? 1.0 : 0.0);
    if (mounted) setState(() => _soundOn = next);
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
    if (!_ready || c == null) {
      return widget.animate
          ? _Shimmer(size: widget.sticker.width.toDouble())
          : _Placeholder(size: widget.sticker.width.toDouble());
    }
    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: c.value.size.width,
            height: c.value.size.height,
            child: VideoPlayer(c),
          ),
        ),
        // Speaker toggle — only shown when the sticker is animating (in view)
        if (widget.animate)
          Positioned(
            right: 4,
            bottom: 4,
            child: GestureDetector(
              onTap: _toggleSound,
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _soundOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
