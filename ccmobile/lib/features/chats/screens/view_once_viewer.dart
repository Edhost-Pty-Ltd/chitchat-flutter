import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:no_screenshot/no_screenshot.dart';
import 'package:video_player/video_player.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/media_service.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';

/// Opens a view-once photo or video full screen. When it closes, the message
/// is marked opened for me (rules: once), and it cannot be opened again.
Future<void> openViewOnceMedia(BuildContext context, ChatMessage m) => Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => ViewOnceViewerScreen(message: m)),
    );

/// Full-screen view-once media: screenshots and screen recording are blocked,
/// there is no save, share, forward or zoom-out to anything else.
class ViewOnceViewerScreen extends ConsumerStatefulWidget {
  const ViewOnceViewerScreen({super.key, required this.message});
  final ChatMessage message;

  @override
  ConsumerState<ViewOnceViewerScreen> createState() => _ViewOnceViewerScreenState();
}

class _ViewOnceViewerScreenState extends ConsumerState<ViewOnceViewerScreen> {
  // Taken now: dispose() must not read providers.
  late final ChatRepository _repo = ref.read(chatRepositoryProvider);
  late final String? _uid = ref.read(currentUidProvider);
  late final MediaService _media = ref.read(mediaServiceProvider);
  VideoPlayerController? _video;
  String? _url;
  Object? _error;
  // Something was shown, so this counts as opened.
  bool _shown = false;
  bool _marked = false;

  bool get _isVideo => widget.message.type == MessageType.video;

  @override
  void initState() {
    super.initState();
    _protect(true);
    unawaited(_load());
  }

  void _protect(bool on) {
    if (kIsWeb) return;
    final ns = NoScreenshot.instance;
    unawaited((on ? ns.screenshotOff() : ns.screenshotOn()).catchError((_) => false));
  }

  Future<void> _load() async {
    try {
      final path = widget.message.media!.path;
      final url = await _media.url(path);
      if (!mounted) return;
      if (_isVideo) {
        // Streamed from the link: nothing is stored on the phone.
        final c = VideoPlayerController.networkUrl(Uri.parse(url));
        await c.initialize();
        if (!mounted) {
          await c.dispose();
          return;
        }
        c.addListener(() {
          if (mounted) setState(() {});
        });
        await c.play();
        setState(() {
          _video = c;
          _url = url;
        });
      } else {
        setState(() => _url = url);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _markOpened() {
    final uid = _uid;
    if (_marked || !_shown || uid == null) return;
    _marked = true;
    unawaited(_repo.markOpened(widget.message.chatId, widget.message.id, uid).catchError((_) {}));
  }

  @override
  void dispose() {
    _markOpened();
    _protect(false);
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final caption = (m.text ?? '').trim();
    final video = _video;
    Widget body;
    if (_error != null) {
      body = const _Message(icon: Ionicons.cloudOfflineOutline, text: 'This is no longer available.');
    } else if (_isVideo) {
      if (video == null) {
        body = const Center(child: CircularProgressIndicator(color: Colors.white));
      } else {
        _shown = true;
        final v = video.value;
        body = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => v.isPlaying ? video.pause() : video.play(),
          child: Stack(
            alignment: Alignment.center,
            children: [
              AspectRatio(aspectRatio: v.aspectRatio == 0 ? 1 : v.aspectRatio, child: VideoPlayer(video)),
              if (!v.isPlaying)
                Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                  child: const Icon(Ionicons.play, color: Colors.white, size: 32),
                ),
            ],
          ),
        );
      }
    } else if (_url == null) {
      body = const Center(child: CircularProgressIndicator(color: Colors.white));
    } else {
      body = InteractiveViewer(
        maxScale: 4,
        child: Center(
          child: Image.network(
            _url!,
            fit: BoxFit.contain,
            // Shown once the picture is on screen (not while it loads).
            frameBuilder: (_, child, frame, _) {
              if (frame != null) _shown = true;
              return child;
            },
            loadingBuilder: (_, child, progress) =>
                progress == null ? child : const Center(child: CircularProgressIndicator(color: Colors.white)),
            errorBuilder: (_, _, _) => const _Message(icon: Ionicons.imageOutline, text: 'This is no longer available.'),
          ),
        ),
      );
    }
    return PopScope(
      onPopInvokedWithResult: (_, _) => _markOpened(),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(child: body),
              Positioned(
                left: 8,
                right: 8,
                top: 4,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Ionicons.close, color: Colors.white, size: 28),
                      onPressed: () {
                        _markOpened();
                        Navigator.of(context).pop();
                      },
                    ),
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(14)),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('1', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                          SizedBox(width: 6),
                          Text('View once', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (caption.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87]),
                    ),
                    child: Text(caption, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
                  ),
                ),
              if (video != null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: caption.isNotEmpty ? 70 : 16,
                  child: VideoProgressIndicator(
                    video,
                    allowScrubbing: true,
                    colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white30, backgroundColor: Colors.white12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white54, size: 44),
            const SizedBox(height: 12),
            Text(text, style: const TextStyle(color: Colors.white70, fontSize: 15)),
          ],
        ),
      );
}
