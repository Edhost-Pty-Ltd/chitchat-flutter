import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

/// One photo or video.
typedef PickedMedia = ({File file, bool isVideo});

/// What the camera hands back: a photo, a video, or a "video note"
/// (front-camera video meant to be sent as-is). [more] holds the rest when
/// several items were picked from the gallery at once (first one in [file]).
typedef CameraResult = ({File file, bool isVideo, bool videoNote, List<PickedMedia> more});

bool _isVideoPath(String path, String? mime) =>
    (mime ?? '').startsWith('video/') ||
    const {'mp4', 'mov', 'm4v', '3gp', 'webm', 'mkv'}.contains(path.split('.').last.toLowerCase());

/// Full-screen camera for the chat composer: VIDEO | PHOTO | VIDEO NOTE
/// modes, flash and grid effects, zoom by swiping the preview up or down,
/// recent gallery thumbnails, and tap-to-shoot / hold-to-record.
class CameraCaptureScreen extends StatefulWidget {
  const CameraCaptureScreen({
    super.key,
    this.startVideoNote = false,
    this.allowVideoNote = true,
    this.maxVideo = const Duration(minutes: 3),
    this.maxPick = 30,
  });

  /// How many items the Gallery button may return at once.
  final int maxPick;

  /// Open straight in VIDEO NOTE mode (the composer's mic-note shortcut).
  final bool startVideoNote;

  /// Status capture has no video notes.
  final bool allowVideoNote;

  /// Longest clip the shutter records (status: 60 s).
  final Duration maxVideo;

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

enum _Mode { video, photo, note }

class _CameraCaptureScreenState extends State<CameraCaptureScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  Duration get _maxVideo => widget.maxVideo;

  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  int _index = 0;
  FlashMode _flash = FlashMode.off;
  _Mode _mode = _Mode.photo;
  bool _grid = false;
  bool _recording = false;
  bool _busy = false;
  bool _closing = false;
  bool _releasing = false;
  bool _audioEnabled = false;
  bool _pickerOpen = false;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  double _zoom = 1.0;
  double _maxZoom = 1.0;
  String? _error;
  List<AssetEntity> _recent = const [];
  double _zoomAtPress = 1.0;
  late final AnimationController _recordProgress =
      AnimationController(vsync: this, duration: _maxVideo)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed && _recording) _stopRecording();
        });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _mode = widget.startVideoNote ? _Mode.note : _Mode.photo;
    _init();
    _loadRecent();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordProgress.dispose();
    // Close buttons and result paths await this. This is only the safety net
    // for an OS-driven route teardown.
    unawaited(_releaseCamera(discardRecording: true));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_releaseCamera(discardRecording: true));
    } else if (state == AppLifecycleState.resumed &&
        !_closing &&
        !_pickerOpen &&
        _controller == null) {
      unawaited(_open(_index));
    }
  }

  /// Stop capture and await native disposal. Waiting here is important on
  /// iOS: otherwise the orange microphone indicator can outlive this page.
  Future<void> _releaseCamera({required bool discardRecording}) async {
    if (_releasing) {
      while (_releasing) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return;
    }
    _releasing = true;
    final c = _controller;
    _controller = null;
    _recordProgress.stop();
    final wasRecording = _recording;
    _recording = false;
    try {
      if (c != null) {
        if (wasRecording || c.value.isRecordingVideo) {
          try {
            final captured = await c.stopVideoRecording();
            if (discardRecording) {
              try {
                await File(captured.path).delete();
              } catch (_) {}
            }
          } catch (_) {}
        }
        await c.dispose().catchError((_) {});
      }
    } finally {
      _audioEnabled = false;
      _releasing = false;
    }
  }

  Future<void> _closeCamera() async {
    if (_closing) return;
    _closing = true;
    await _releaseCamera(discardRecording: true);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _returnResult(CameraResult result) async {
    if (_closing) return;
    _closing = true;
    await _releaseCamera(discardRecording: false);
    if (mounted) Navigator.of(context).pop(result);
  }

  Future<void> _init() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) throw CameraException('none', 'No camera');
      final front = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      final back = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      // Video notes shoot front camera first, like WhatsApp.
      await _open(
        widget.startVideoNote && front >= 0
            ? front
            : (back >= 0 ? back : 0),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'The camera could not be opened. Allow camera access in Settings.',
        );
      }
    }
  }

  Future<void> _open(int index, {bool? withAudio}) async {
    if (_closing) return;
    final old = _controller;
    _controller = null;
    if (mounted) setState(() {});
    await old?.dispose();
    final audio = withAudio ?? _mode != _Mode.photo;
    final c = CameraController(
      _cameras[index],
      ResolutionPreset.high,
      // Photos do not need the microphone. It is enabled lazily only for
      // video/video-note capture.
      enableAudio: audio,
    );
    try {
      await c.initialize();
      await c.setFlashMode(_flash);
      _zoom = 1.0;
      _maxZoom = await c.getMaxZoomLevel().catchError((_) => 1.0);
      await c.setZoomLevel(1.0);
    } catch (_) {
      await c.dispose();
      if (mounted) {
        setState(
          () => _error = 'The camera could not be opened. Allow camera and microphone access in Settings.',
        );
      }
      return;
    }
    if (!mounted || _closing || _lifecycle != AppLifecycleState.resumed) {
      await c.dispose();
      return;
    }
    setState(() {
      _index = index;
      _controller = c;
      _audioEnabled = audio;
      _error = null;
    });
  }

  Future<void> _loadRecent() async {
    final state = await PhotoManager.requestPermissionExtend();
    if (!state.hasAccess) return;
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      onlyAll: true,
    );
    if (paths.isEmpty) return;
    final list = await paths.first.getAssetListPaged(page: 0, size: 20);
    if (mounted) setState(() => _recent = list);
  }

  void _flip() {
    if (_cameras.length < 2 || _recording) return;
    HapticFeedback.selectionClick();
    _open((_index + 1) % _cameras.length);
  }

  Future<void> _toggleFlash() async {
    final next = switch (_flash) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      _ => FlashMode.off,
    };
    setState(() => _flash = next);
    await _controller?.setFlashMode(next).catchError((_) {});
  }

  Future<void> _toggleGrid() async {
    setState(() => _grid = !_grid);
  }

  Future<void> _zoomBy(double dy) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final max = _maxZoom.clamp(1.0, 6.0);
    final next = (_zoom - dy / 240).clamp(1.0, max);
    _zoom = next;
    await c.setZoomLevel(next).catchError((_) {});
    if (mounted) setState(() {});
  }

  /// Tap on the shutter: photo in PHOTO mode, start/stop in the video modes.
  Future<void> _shutterTap() async {
    if (_mode == _Mode.photo) return _shoot();
    if (_recording) return _stopRecording();
    return _startRecording();
  }

  /// The 1× button: step through 1×, 2× and the widest zoom the lens allows.
  Future<void> _cycleZoom() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final stops = <double>{1.0, if (_maxZoom >= 2) 2.0, if (_maxZoom >= 5) 5.0}.toList();
    final i = stops.indexWhere((z) => z > _zoom + 0.05);
    final next = i < 0 ? 1.0 : stops[i];
    _zoom = next;
    HapticFeedback.selectionClick();
    await c.setZoomLevel(next).catchError((_) {});
    if (mounted) setState(() {});
  }

  /// Switching to VIDEO NOTE turns to the front camera, like WhatsApp.
  Future<void> _setMode(_Mode m) async {
    if (_recording || m == _mode) return;
    final wantsAudio = m != _Mode.photo;
    setState(() => _mode = m);
    var nextIndex = _index;
    if (m == _Mode.note && _cameras.isNotEmpty) {
      final front = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.front);
      if (front >= 0) nextIndex = front;
    }
    if (nextIndex != _index || wantsAudio != _audioEnabled) {
      await _open(nextIndex, withAudio: wantsAudio);
    }
  }

  Future<void> _shoot() async {
    final c = _controller;
    if (c == null || _busy || _recording) return;
    _busy = true;
    try {
      HapticFeedback.mediumImpact();
      final x = await c.takePicture();
      if (mounted) {
        await _returnResult((file: File(x.path), isVideo: false, videoNote: false, more: const <PickedMedia>[]));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not take the photo. Try again.');
    } finally {
      _busy = false;
    }
  }

  Future<void> _startRecording() async {
    if (_recording || _busy || _closing) return;
    var c = _controller;
    if (c == null) return;
    // PHOTO supports hold-for-video, but its preview intentionally has no
    // audio session. Reopen with audio just before recording.
    if (!_audioEnabled) {
      _busy = true;
      await _open(_index, withAudio: true);
      _busy = false;
      c = _controller;
      if (c == null || _closing) return;
    }
    try {
      await c.startVideoRecording();
      HapticFeedback.heavyImpact();
      setState(() => _recording = true);
      _recordProgress.forward(from: 0);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not start recording. Allow microphone access in Settings.',
        );
      }
    }
  }

  Future<void> _stopRecording() async {
    final c = _controller;
    if (c == null || !_recording) return;
    _recordProgress.stop();
    setState(() => _recording = false);
    try {
      final x = await c.stopVideoRecording();
      if (mounted) {
        await _returnResult((
          file: File(x.path),
          isVideo: true,
          videoNote: _mode == _Mode.note,
          more: const <PickedMedia>[],
        ));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save the video. Try again.');
    }
  }

  Future<void> _pickRecent(AssetEntity a) async {
    final video = a.type == AssetType.video;
    final f = await a.file;
    if (f != null && mounted) {
      await _returnResult((file: f, isVideo: video, videoNote: false, more: const <PickedMedia>[]));
    }
  }

  /// Gallery button / grab handle: the system picker with multi-select.
  Future<void> _systemGallery() async {
    if (_pickerOpen || _closing) return;
    _pickerOpen = true;
    await _releaseCamera(discardRecording: true);
    List<XFile> picked = const [];
    try {
      picked = widget.maxPick > 1
          ? await ImagePicker().pickMultipleMedia(maxWidth: 2400, imageQuality: 88, limit: widget.maxPick)
          : [?await ImagePicker().pickMedia(maxWidth: 2400, imageQuality: 88)];
    } catch (_) {}
    _pickerOpen = false;
    if (!mounted) return;
    if (picked.isEmpty) {
      await _open(_index);
      return;
    }
    final items = [
      for (final x in picked.take(widget.maxPick)) (file: File(x.path), isVideo: _isVideoPath(x.path, x.mimeType)),
    ];
    await _returnResult((file: items.first.file, isVideo: items.first.isVideo, videoNote: false, more: items.skip(1).toList()));
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final pad = MediaQuery.paddingOf(context);
    final scheme = Theme.of(context).colorScheme;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          Positioned.fill(
            child: c == null || !c.value.isInitialized
                ? Center(
                    child: _error == null
                        ? const CircularProgressIndicator.adaptive()
                        : Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ),
                  )
                : GestureDetector(
                    onVerticalDragUpdate: (d) => _zoomBy(d.delta.dy),
                    child: ClipRect(
                      child: FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: c.value.previewSize?.height ?? 1080,
                          height: c.value.previewSize?.width ?? 1920,
                          child: CameraPreview(c),
                        ),
                      ),
                    ),
                  ),
          ),
          if (_grid && c != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GridPainter(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
              ),
            ),
          // Top: close + flash/effects.
          Positioned(
            top: pad.top + 8,
            left: 14,
            right: 14,
            child: Row(children: [
              _DarkCircle(
                icon: Icons.close_rounded,
                tooltip: 'Close',
                onTap: _closeCamera,
              ),
              const Spacer(),
              if (_recording)
                AnimatedBuilder(
                  animation: _recordProgress,
                  builder: (_, _) {
                    final s = (_recordProgress.value * _maxVideo.inSeconds)
                        .floor();
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.error,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    );
                  },
                ),
              const Spacer(),
              _DarkCircle(
                icon: switch (_flash) {
                  FlashMode.off => Icons.flash_off_rounded,
                  FlashMode.auto => Icons.flash_auto_rounded,
                  _ => Icons.flash_on_rounded,
                },
                tooltip: 'Flash',
                onTap: _toggleFlash,
              ),
            ]),
          ),
          // Zoom hint + level.
          if (c != null && _zoom > 1.01)
            Positioned(
              top: pad.top + 64,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_zoom.toStringAsFixed(1)}×',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          // Bottom: recent strip, shutter row, mode tabs.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // Grab handle: swipe up (or tap) for the full gallery.
              if (!_recording)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _systemGallery,
                  onVerticalDragEnd: (d) {
                    if ((d.primaryVelocity ?? 0) < -200) _systemGallery();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 60, vertical: 10),
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                ),
              if (_recent.isNotEmpty && !_recording)
                SizedBox(
                  height: 100,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: _recent.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 3),
                    itemBuilder: (_, i) => GestureDetector(
                      onTap: () => _pickRecent(_recent[i]),
                      child: _RecentThumb(asset: _recent[i]),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                _DarkCircle(
                  icon: Icons.photo_library_outlined,
                  tooltip: 'Gallery',
                  size: 48,
                  onTap: _systemGallery,
                ),
                _DarkCircle(
                  icon: Icons.auto_fix_high_rounded,
                  tooltip: _grid ? 'Hide grid' : 'Effects and grid',
                  size: 48,
                  onTap: _toggleGrid,
                ),
                GestureDetector(
                  onTap: _shutterTap,
                  onLongPressStart: (_) {
                    _zoomAtPress = _zoom;
                    _startRecording();
                  },
                  // Slide the finger up while holding to zoom in, down to zoom out.
                  onLongPressMoveUpdate: (d) {
                    final c = _controller;
                    if (c == null) return;
                    final next = (_zoomAtPress - d.offsetFromOrigin.dy / 160).clamp(1.0, _maxZoom.clamp(1.0, 6.0));
                    _zoom = next;
                    c.setZoomLevel(next).catchError((_) {});
                    setState(() {});
                  },
                  onLongPressEnd: (_) => _stopRecording(),
                  child: AnimatedBuilder(
                    animation: _recordProgress,
                    builder: (_, _) => SizedBox(
                      width: 82,
                      height: 82,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: _recording ? _recordProgress.value : 0,
                            strokeWidth: 5,
                            color: scheme.error,
                            backgroundColor: Colors.white,
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: _recording ? 34 : 64,
                            height: _recording ? 34 : 64,
                            decoration: BoxDecoration(
                              color: _recording ? scheme.error : Colors.white,
                              borderRadius: BorderRadius.circular(
                                _recording ? 8 : 32,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                _ZoomChip(zoom: _zoom, onTap: _cycleZoom),
                _DarkCircle(
                  icon: Icons.cameraswitch_outlined,
                  tooltip: 'Flip camera',
                  size: 48,
                  onTap: _recording ? () {} : _flip,
                ),
              ]),
              const SizedBox(height: 18),
              // Mode tabs on a black strip under the preview.
              Container(
                width: double.infinity,
                color: Colors.black,
                padding: EdgeInsets.fromLTRB(0, 14, 0, pad.bottom + 14),
                child: _recording
                    ? const SizedBox(height: 20)
                    : _ModeTabs(mode: _mode, allowNote: widget.allowVideoNote, onChanged: _setMode),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _ModeTabs extends StatelessWidget {
  const _ModeTabs({required this.mode, required this.onChanged, this.allowNote = true});
  final _Mode mode;
  final bool allowNote;
  final ValueChanged<_Mode> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget tab(String label, _Mode value) => GestureDetector(
      onTap: () => onChanged(value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Text(
          label,
          style: TextStyle(
            color: mode == value ? const Color(0xFFFFC94D) : Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 14,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
    return Center(
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        tab('VIDEO', _Mode.video),
        tab('PHOTO', _Mode.photo),
        if (allowNote) tab('VIDEO NOTE', _Mode.note),
      ]),
    );
  }
}

/// Zoom level chip between the shutter and the flip button ("1×").
class _ZoomChip extends StatelessWidget {
  const _ZoomChip({required this.zoom, required this.onTap});
  final double zoom;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = zoom < 1.05 ? '1×' : '${zoom.toStringAsFixed(zoom % 1 < 0.05 ? 0 : 1)}×';
    return Tooltip(
      message: 'Zoom',
      child: Material(
        color: Colors.black.withValues(alpha: 0.35),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: const Color(0xFFFFC94D),
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.7;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(
        Offset(size.width * i / 3, 0),
        Offset(size.width * i / 3, size.height),
        paint,
      );
      canvas.drawLine(
        Offset(0, size.height * i / 3),
        Offset(size.width, size.height * i / 3),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.color != color;
}

class _RecentThumb extends StatefulWidget {
  const _RecentThumb({required this.asset});
  final AssetEntity asset;

  @override
  State<_RecentThumb> createState() => _RecentThumbState();
}

class _RecentThumbState extends State<_RecentThumb> {
  late final Future<Uint8List?> _data = widget.asset.thumbnailDataWithSize(
    const ThumbnailSize(160, 216),
    quality: 70,
  );

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: SizedBox(
      width: 74,
      height: 100,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FutureBuilder<Uint8List?>(
            future: _data,
            builder: (_, s) => s.data == null
                ? const ColoredBox(color: Color(0x33FFFFFF))
                : Image.memory(s.data!, fit: BoxFit.cover),
          ),
          if (widget.asset.type == AssetType.video)
            const Positioned(
              right: 4,
              bottom: 4,
              child: Icon(
                Icons.play_circle_fill_rounded,
                color: Colors.white,
                size: 16,
              ),
            ),
        ],
      ),
    ),
  );
}

class _DarkCircle extends StatelessWidget {
  const _DarkCircle({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 44,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: Colors.black.withValues(alpha: 0.35),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, color: Colors.white, size: size * 0.5),
        ),
      ),
    ),
  );
}