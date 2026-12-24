import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../../core/storage/chat_media_cache.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/storage/app_image_cache.dart';

/// Full-screen photo (pinch to zoom) or video player.
class MediaViewerScreen extends ConsumerWidget {
  const MediaViewerScreen({super.key, required this.path, required this.isVideo, this.caption, this.title});
  final String path;
  final bool isVideo;
  final String? caption;
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(storageUrlProvider(path));
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: title == null ? null : Text(title!, style: const TextStyle(color: Colors.white, fontSize: 16)),
        actions: [
          if (url.value != null)
            IconButton(
              tooltip: 'Share',
              icon: const Icon(Icons.share_outlined),
              onPressed: () => SharePlus.instance.share(ShareParams(uri: Uri.parse(url.value!))),
            ),
        ],
      ),
      body: url.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e),
        data: (u) {
          if (u == null) {
            return const EmptyState(icon: Icons.lock_outline, title: 'This media is not available');
          }
          return Column(children: [
            Expanded(
              child: isVideo
                  ? _VideoView(path: path, url: u)
                  : PhotoView(
                      // The image cache the chat bubbles use (key: storage path).
                      imageProvider: CachedNetworkImageProvider(u, cacheKey: path, cacheManager: appImageCache),
                      minScale: PhotoViewComputedScale.contained,
                      maxScale: PhotoViewComputedScale.covered * 4,
                      heroAttributes: PhotoViewHeroAttributes(tag: path),
                    ),
            ),
            if (caption != null && caption!.isNotEmpty)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(caption!, style: const TextStyle(color: Colors.white, fontSize: 15)),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class _VideoView extends StatefulWidget {
  const _VideoView({required this.path, required this.url});
  final String path;
  final String url;
  @override
  State<_VideoView> createState() => _VideoViewState();
}
class _VideoViewState extends State<_VideoView> {
  VideoPlayerController? _c;
  Object? _error;
  @override
  void initState() {
    super.initState();
    _open();
  }

  /// Downloaded once, then played from the phone (ChatMediaCache).
  Future<void> _open() async {
    try {
      final cache = ChatMediaCache.instance;
      var file = await cache.cached(widget.path);
      if (file == null) {
        final download = cache.fetch(widget.path, () async => widget.url);
        if (mounted) setState(() {}); // show its progress
        file = await download;
      }
      final c = file != null ? VideoPlayerController.file(file) : VideoPlayerController.networkUrl(Uri.parse(widget.url));
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      c.addListener(() {
        if (mounted) setState(() {});
      });
      setState(() => _c = c);
      await c.play();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    if (_error != null) return const EmptyState(icon: Icons.videocam_off_outlined, title: 'This video could not be played');
    final c = _c;
    if (c == null || !c.value.isInitialized) {
      final p = ChatMediaCache.instance.progress(widget.path);
      return Center(
        child: p == null
            ? const LoadingView()
            : ValueListenableBuilder<double>(
                valueListenable: p,
                builder: (_, v, _) => Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: CircularProgressIndicator(value: v == 0 ? null : v, strokeWidth: 3, color: Colors.white, backgroundColor: Colors.white24),
                  ),
                  const SizedBox(height: 12),
                  Text('Downloading ${(v * 100).round()}%', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                ]),
              ),
      );
    }
    return GestureDetector(
      onTap: () => c.value.isPlaying ? c.pause() : c.play(),
      child: Stack(alignment: Alignment.center, children: [
        AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
        if (!c.value.isPlaying) const Icon(Icons.play_circle_fill, size: 72, color: Colors.white70),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.all(12)),
        ),
      ]),
    );
  }
}
