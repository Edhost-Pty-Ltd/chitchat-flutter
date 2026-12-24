import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../storage/media_service.dart';
import '../storage/app_image_cache.dart';

/// Open someone's profile (or group) photo full screen. [heroTag] matches the
/// tapped [Avatar] so the photo grows out of it. Does nothing without a photo.
Future<void> showProfilePhoto(
  BuildContext context, {
  required String? photoPath,
  required String name,
  Object? heroTag,
}) async {
  if (photoPath == null) return;
  HapticFeedback.selectionClick();
  await Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => ProfilePhotoViewer(photoPath: photoPath, name: name, heroTag: heroTag),
      transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
    ),
  );
}

/// Full-screen profile photo: pinch or double-tap to zoom, drag down to
/// close (the background fades while dragging; a short pull springs back).
class ProfilePhotoViewer extends ConsumerStatefulWidget {
  const ProfilePhotoViewer({super.key, required this.photoPath, required this.name, this.heroTag});
  final String photoPath;
  final String name;
  final Object? heroTag;

  @override
  ConsumerState<ProfilePhotoViewer> createState() => _ProfilePhotoViewerState();
}

class _ProfilePhotoViewerState extends ConsumerState<ProfilePhotoViewer> with SingleTickerProviderStateMixin {
  static const _closeDistance = 110.0;
  static const _closeVelocity = 700.0;

  final _zoom = TransformationController();
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 200))
    ..addListener(() => setState(() => _dy = _backFrom * (1 - Curves.easeOut.transform(_back.value))));
  double _dy = 0;
  double _backFrom = 0;
  bool _zoomed = false;
  TapDownDetails? _doubleTapAt;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final z = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (z != _zoomed) setState(() => _zoomed = z);
    });
  }

  @override
  void dispose() {
    _zoom.dispose();
    _back.dispose();
    super.dispose();
  }

  void _dragUpdate(DragUpdateDetails d) {
    _back.stop();
    setState(() => _dy = (_dy + d.delta.dy).clamp(-60.0, double.infinity));
  }

  void _dragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (_dy > _closeDistance || v > _closeVelocity) {
      Navigator.of(context).pop();
      return;
    }
    _backFrom = _dy;
    _back.forward(from: 0);
  }

  void _toggleZoom() {
    if (_zoomed) {
      _zoom.value = Matrix4.identity();
      return;
    }
    final p = _doubleTapAt?.localPosition ?? MediaQuery.sizeOf(context).center(Offset.zero);
    const s = 2.5;
    _zoom.value = Matrix4.identity()
      ..translateByDouble(-p.dx * (s - 1), -p.dy * (s - 1), 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    final url = ref.watch(storageUrlProvider(widget.photoPath)).value;
    final cached = ref.read(mediaServiceProvider).cachedUrl(widget.photoPath);
    final src = url ?? cached;
    final pull = (_dy.clamp(0.0, 400.0)) / 400;
    final pad = MediaQuery.paddingOf(context);

    Widget photo = src == null
        ? const Center(child: CircularProgressIndicator.adaptive(valueColor: AlwaysStoppedAnimation<Color>(Colors.white)))
        : Image(
            image: CachedNetworkImageProvider(src, cacheKey: widget.photoPath, cacheManager: appImageCache),
            fit: BoxFit.contain,
            gaplessPlayback: true,
            loadingBuilder: (_, child, progress) => progress == null
                ? child
                : Stack(alignment: Alignment.center, children: [
                    child,
                    const CircularProgressIndicator.adaptive(valueColor: AlwaysStoppedAnimation<Color>(Colors.white)),
                  ]),
          );
    if (widget.heroTag != null) photo = Hero(tag: widget.heroTag!, child: photo);

    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 1 - pull * 0.85),
      body: Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            // Drag down to close only while not zoomed (then the drag pans).
            onVerticalDragUpdate: _zoomed ? null : _dragUpdate,
            onVerticalDragEnd: _zoomed ? null : _dragEnd,
            onDoubleTapDown: (d) => _doubleTapAt = d,
            onDoubleTap: _toggleZoom,
            child: Transform.translate(
              offset: Offset(0, _dy),
              child: Transform.scale(
                scale: 1 - pull * 0.25,
                child: InteractiveViewer(
                  transformationController: _zoom,
                  minScale: 1,
                  maxScale: 5,
                  panEnabled: _zoomed,
                  child: SizedBox.expand(child: photo),
                ),
              ),
            ),
          ),
        ),
        // Top bar fades out while dragging.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Opacity(
            opacity: (1 - pull * 3).clamp(0.0, 1.0),
            child: Container(
              padding: EdgeInsets.fromLTRB(4, pad.top + 4, 16, 8),
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black54, Colors.transparent]),
              ),
              child: Row(children: [
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                Expanded(
                  child: Text(
                    widget.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
