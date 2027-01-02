import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/media/video_edit.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/sticker_repository.dart';
import '../domain/sticker.dart';

/// Makes a sticker from a photo or a video and saves it to my collection.
/// Pops with the new [Sticker], or null when cancelled.
///
/// Photo: pinch to zoom out or in (up to 10x), drag to place, and what is
/// inside the square is exported as a 512 px PNG (transparency is kept).
/// Video: pick which 5 seconds to use; the clip keeps its original audio.
/// The sticker plays silently by default; the viewer can tap the speaker
/// button to hear the sound.
class StickerEditorScreen extends ConsumerStatefulWidget {
  const StickerEditorScreen({
    super.key,
    required this.file,
    required this.isVideo,
  });

  final File file;
  final bool isVideo;

  @override
  ConsumerState<StickerEditorScreen> createState() =>
      _StickerEditorScreenState();
}

class _StickerEditorScreenState extends ConsumerState<StickerEditorScreen> {
  static const _outSize = 512;
  static const _minVideoSeconds = 1;
  static const _maxVideoSeconds = Sticker.maxVideoSeconds;

  final _boundary = GlobalKey();
  final _viewer = TransformationController();

  // Video.
  VideoPlayerController? _video;
  List<Uint8List> _frames = const [];
  Duration _length = Duration.zero;
  Duration _start = Duration.zero;
  Duration _duration = const Duration(
    seconds: _maxVideoSeconds,
  ); // User-adjustable
  bool _videoReady = false;
  String? _videoError;

  Duration get _end {
    final e = _start + _duration;
    return e < Duration.zero ? Duration.zero : (e > _length ? _length : e);
  }

  @override
  void initState() {
    super.initState();
    if (widget.isVideo) {
      unawaited(_initVideo());
    }
  }

  Future<void> _initVideo() async {
    final c = VideoPlayerController.file(
      widget.file,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _video = c;
    try {
      await c.initialize();
      await c.setVolume(
        0,
      ); // Preview is muted in the editor; sound plays in the viewer.
      _length = c.value.duration;
      // Default duration: 5 seconds or video length, whichever is shorter.
      setState(() {
        _duration = _length < const Duration(seconds: _maxVideoSeconds)
            ? _length
            : const Duration(seconds: _maxVideoSeconds);
      });
      c.addListener(_loop);
      await c.play();
      if (mounted) setState(() => _videoReady = true);
      if (VideoEdit.supported) {
        final f = await VideoEdit.thumbnails(widget.file.path, count: 10);
        if (mounted) setState(() => _frames = f);
      }
    } catch (_) {
      if (mounted) setState(() => _videoError = 'This video cannot be opened.');
    }
  }

  /// Loops inside the chosen window.
  void _loop() {
    final c = _video;
    if (c == null || !c.value.isPlaying) return;
    if (c.value.position >= _end) unawaited(c.seekTo(_start));
  }

  void _moveWindow(Duration start) {
    final max = _length - _duration;
    setState(
      () => _start = start < Duration.zero
          ? Duration.zero
          : (start > max ? max : start),
    );
    unawaited(_video?.seekTo(_start));
  }

  void _setDuration(Duration d) {
    final minD = const Duration(seconds: _minVideoSeconds);
    final maxD = Duration(seconds: _maxVideoSeconds) > _length
        ? _length
        : const Duration(seconds: _maxVideoSeconds);
    final clamped = d < minD ? minD : (d > maxD ? maxD : d);
    setState(() {
      _duration = clamped;
      // If the new duration would push the end past the video length, shift start back.
      if (_start + _duration > _length) {
        final shifted = _length - _duration;
        _start = shifted < Duration.zero ? Duration.zero : shifted;
      }
    });
    unawaited(_video?.seekTo(_start));
  }

  @override
  void dispose() {
    _video?.removeListener(_loop);
    _video?.dispose();
    _viewer.dispose();
    super.dispose();
  }

  Future<Sticker?> _build() async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) throw const AppException('Sign in to make stickers.');
    final repo = ref.read(stickerRepositoryProvider);
    if (widget.isVideo) {
      File out = widget.file;
      int? startMs;
      int? endMs;
      if (VideoEdit.supported) {
        await _video?.pause();
        out = await VideoEdit.trim(widget.file.path, _start, _end);
      } else {
        // No cutter on this platform: keep the video and play only the window.
        startMs = _start.inMilliseconds;
        endMs = (_length < _end ? _length : _end).inMilliseconds;
      }
      if (await out.length() > StickerRepository.maxBytes) {
        throw const AppException(
          'This clip is too large for a sticker. Choose a shorter or smaller video.',
        );
      }
      final size = _video!.value.size;
      return repo.create(
        uid,
        out,
        isVideo: true,
        width: size.width.round(),
        height: size.height.round(),
        startMs: startMs,
        endMs: endMs,
      );
    }
    final file = await _renderImage();
    return repo.create(
      uid,
      file,
      isVideo: false,
      width: _outSize,
      height: _outSize,
    );
  }

  /// What is inside the square, as a 512 x 512 PNG.
  Future<File> _renderImage() async {
    final box =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: _outSize / box.size.width);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) {
      throw const AppException('The sticker could not be made.');
    }
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/sticker_${const Uuid().v4()}.png');
    return f.writeAsBytes(data.buffer.asUint8List(), flush: true);
  }

  Future<void> _save() async {
    final s = await runWithProgress<Sticker?>(
      context,
      _build,
      label: 'Saving sticker...',
    );
    if (s != null && mounted) Navigator.of(context).pop(s);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF0B0B0C),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0B0C),
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Create sticker'),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final side = (box.maxWidth - 40)
                .clamp(160.0, 420.0)
                .clamp(0.0, box.maxHeight - 190);
            return Column(
              children: [
                Expanded(
                  child: Center(
                    child: widget.isVideo
                        ? _videoPreview(side)
                        : _imageEditor(side),
                  ),
                ),
                if (widget.isVideo && _videoReady && _length > _duration) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _WindowPicker(
                      frames: _frames,
                      length: _length,
                      start: _start,
                      span: _duration,
                      onChanged: _moveWindow,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (widget.isVideo && _videoReady) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        const Text(
                          'Duration:',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        Expanded(
                          child: Slider(
                            value: _duration.inSeconds.toDouble(),
                            min: _minVideoSeconds.toDouble(),
                            max: _maxVideoSeconds.toDouble().clamp(
                              _minVideoSeconds.toDouble(),
                              _length.inSeconds.toDouble(),
                            ),
                            divisions: (_maxVideoSeconds - _minVideoSeconds)
                                .clamp(
                                  1,
                                  _length.inSeconds - _minVideoSeconds + 1,
                                ),
                            label: '${_duration.inSeconds}s',
                            onChanged: (v) =>
                                _setDuration(Duration(seconds: v.round())),
                          ),
                        ),
                        Text(
                          '${_duration.inSeconds}s',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    widget.isVideo
                        ? (_length > _duration
                              ? 'Drag to choose ${_duration.inSeconds}s clip. Tap the speaker when viewing to hear sound.'
                              : 'Tap the speaker when viewing to hear sound.')
                        : 'Pinch to zoom, drag to move. Everything inside the square is your sticker.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: widget.isVideo && !_videoReady ? null : _save,
                      child: const Text(
                        'Save sticker',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _imageEditor(double side) => SizedBox(
    width: side,
    height: side,
    child: Stack(
      fit: StackFit.expand,
      children: [
        const CustomPaint(painter: _CheckerPainter()),
        RepaintBoundary(
          key: _boundary,
          child: InteractiveViewer(
            transformationController: _viewer,
            minScale: 0.2,
            maxScale: 10,
            boundaryMargin: const EdgeInsets.all(double.infinity),
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: side,
              height: side,
              child: Image.file(
                widget.file,
                fit: BoxFit.contain,
                cacheWidth: 2048,
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _videoPreview(double side) {
    final c = _video;
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white, width: 2),
        color: const Color(0xFF1C1C1E),
      ),
      clipBehavior: Clip.antiAlias,
      child: _videoError != null
          ? Center(
              child: Text(
                _videoError!,
                style: const TextStyle(color: Colors.white70),
              ),
            )
          : !_videoReady || c == null
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
          : FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: c.value.size.width,
                height: c.value.size.height,
                child: VideoPlayer(c),
              ),
            ),
    );
  }
}

/// A grey grid behind the photo, so transparent parts are visible.
class _CheckerPainter extends CustomPainter {
  const _CheckerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 12.0;
    final a = Paint()..color = const Color(0xFF2A2A2D);
    final b = Paint()..color = const Color(0xFF353538);
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = 0; x * cell < size.width; x++) {
        canvas.drawRect(
          Rect.fromLTWH(x * cell, y * cell, cell, cell),
          (x + y).isEven ? a : b,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter old) => false;
}

/// Video frames with a fixed 5-second frame that slides along them.
class _WindowPicker extends StatelessWidget {
  const _WindowPicker({
    required this.frames,
    required this.length,
    required this.start,
    required this.span,
    required this.onChanged,
  });

  final List<Uint8List> frames;
  final Duration length;
  final Duration start;
  final Duration span;
  final ValueChanged<Duration> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth;
      final total = length.inMilliseconds.clamp(1, 1 << 31);
      final frameW = w * span.inMilliseconds / total;
      final left = w * start.inMilliseconds / total;
      Duration at(double px) =>
          Duration(milliseconds: (px / w * total).round());
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Tap to jump the frame there; drag to slide it.
        onTapDown: (d) => onChanged(at(d.localPosition.dx - frameW / 2)),
        onHorizontalDragUpdate: (d) =>
            onChanged(at(d.localPosition.dx - frameW / 2)),
        child: SizedBox(
          height: 56,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: frames.isEmpty
                      ? const ColoredBox(color: Color(0xFF2C2C2E))
                      : Row(
                          children: [
                            for (final f in frames)
                              Expanded(
                                child: Image.memory(
                                  f,
                                  fit: BoxFit.cover,
                                  height: 56,
                                  gaplessPlayback: true,
                                ),
                              ),
                          ],
                        ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: left,
                child: const ColoredBox(color: Color(0xAA000000)),
              ),
              Positioned(
                left: left + frameW,
                top: 0,
                bottom: 0,
                right: 0,
                child: const ColoredBox(color: Color(0xAA000000)),
              ),
              Positioned(
                left: left,
                width: frameW,
                top: -2,
                bottom: -2,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
