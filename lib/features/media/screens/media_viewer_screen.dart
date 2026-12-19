import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../../core/storage/media_service.dart';
import '../../../core/widgets/state_views.dart';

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
                  ? _VideoView(url: u)
                  : PhotoView(
                      imageProvider: NetworkImage(u),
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
  const _VideoView({required this.url});
  final String url;
  @override
  State<_VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<_VideoView> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  Object? _error;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (mounted) setState(() {});
      _c.play();
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e);
    });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return const EmptyState(icon: Icons.videocam_off_outlined, title: 'This video could not be played');
    if (!_c.value.isInitialized) return const LoadingView();
    return GestureDetector(
      onTap: () => _c.value.isPlaying ? _c.pause() : _c.play(),
      child: Stack(alignment: Alignment.center, children: [
        AspectRatio(aspectRatio: _c.value.aspectRatio, child: VideoPlayer(_c)),
        if (!_c.value.isPlaying) const Icon(Icons.play_circle_fill, size: 72, color: Colors.white70),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: VideoProgressIndicator(_c, allowScrubbing: true, padding: const EdgeInsets.all(12)),
        ),
      ]),
    );
  }
}
