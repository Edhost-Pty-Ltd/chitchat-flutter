import 'dart:async';
import 'dart:math' as math;

import 'package:animated_face_detection/animated_face_detection.dart';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_brightness/screen_brightness.dart';

import '../../../core/platform/platform_info.dart';

/// What the liveness page returns.
class LivenessOutcome {
  const LivenessOutcome.passed(this.photoPath) : failure = null;
  const LivenessOutcome.failed(this.failure) : photoPath = null;

  /// Frontal photo taken right after the last step (JPEG file).
  final String? photoPath;
  final FaceDetectionFailureReason? failure;
  bool get passed => photoPath != null;
}

/// Full-screen face check: white page, oval camera with a live face mesh,
/// screen at full brightness (restored on exit), animated step prompts.
class FaceLivenessPage extends StatefulWidget {
  const FaceLivenessPage({
    super.key,
    required this.steps,
    required this.accent,
    this.title,
  });

  final List<RecognitionStepItem> steps;
  final Color accent;
  final String? title;

  @override
  State<FaceLivenessPage> createState() => _FaceLivenessPageState();
}

class _FaceLivenessPageState extends State<FaceLivenessPage>
    with TickerProviderStateMixin {
  // No timeout - let users take their time
  // static const _flowTimeout = Duration(seconds: 90);

  CameraController? _camera;
  CameraDescription? _description;

  late final LivenessEngine _engine = LivenessEngine(
    steps: widget.steps,
    thresholds: AnimatedFaceDetection.instance.thresholdConfig,
    options: const LivenessOptions(
      stepTimeout: Duration(minutes: 10),
    ), // Extended timeout
  );

  final _detector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true,
      enableLandmarks: true,
      enableTracking: true,
      performanceMode: FaceDetectorMode.fast,
      minFaceSize: 0.15,
    ),
  );
  final _meshDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableContours: true,
      performanceMode: FaceDetectorMode.fast,
    ),
  );

  final _clock = Stopwatch();
  static final bool _mirroredStream = PlatformInfo.isIOS;

  bool _busy = false;
  bool _captured = false;
  bool _done = false;
  int _frame = 0;
  Size? _upright;

  /// iOS sent the frames sideways (its rotation was not applied): the
  /// preview is turned a quarter here and ML Kit is told the same.
  bool _rotatePreview = false;
  Face? _meshFace;
  FaceGuidance _guidance = FaceGuidance.noFace;
  int _stepIndex = 0;
  String? _error;
  // Timer? _flowTimer; // Removed - no timeout

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  // Scanner animation for premium effect
  late final AnimationController _scanner = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    // The face check is done in portrait. A turned phone (or one lying flat)
    // otherwise gave a sideways camera picture on some devices.
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]).catchError((_) {}),
    );
    unawaited(
      ScreenBrightness.instance
          .setApplicationScreenBrightness(1.0)
          .catchError((_) {}),
    );
    // No flow timeout - users can take as long as they need
    _start();
  }

  @override
  void dispose() {
    // _flowTimer?.cancel(); // No timer to cancel
    _pulse.dispose();
    _scanner.dispose(); // Dispose scanner animation
    final c = _camera;
    _camera = null;
    if (c != null) {
      if (c.value.isStreamingImages) c.stopImageStream().catchError((_) {});
      c.dispose();
    }
    _detector.close();
    _meshDetector.close();
    // Back to every orientation the app allows (Info.plist / manifest).
    unawaited(
      SystemChrome.setPreferredOrientations(const []).catchError((_) {}),
    );
    unawaited(
      ScreenBrightness.instance.resetApplicationScreenBrightness().catchError(
        (_) {},
      ),
    );
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final cameras = await availableCameras();
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: PlatformInfo.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.nv21,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      // Frames and preview always upright for a phone held in portrait,
      // whatever the plugin reads from the motion sensor at this moment.
      try {
        await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      } catch (_) {}
      _description = front;
      setState(() => _camera = controller);
      _clock.start();
      await controller.startImageStream(_onImage);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = 'The camera could not be opened. Allow camera access and try again.',
        );
      }
    }
  }

  InputImage? _toInput(CameraImage image) {
    final d = _description;
    if (d == null || image.planes.isEmpty) return null;
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;
    final raw = Size(image.width.toDouble(), image.height.toDouble());
    InputImageRotation rotation;
    if (PlatformInfo.isIOS) {
      // The plugin rotates iOS frames to the locked portrait orientation.
      // If one still arrives sideways, turn it here (preview and ML Kit)
      // instead of showing the face on its side.
      final sideways = raw.width > raw.height;
      rotation = sideways
          ? InputImageRotation.rotation90deg
          : InputImageRotation.rotation0deg;
      _upright = sideways ? Size(raw.height, raw.width) : raw;
      if (sideways != _rotatePreview && mounted) {
        setState(() => _rotatePreview = sideways);
      }
    } else {
      rotation =
          InputImageRotationValue.fromRawValue(d.sensorOrientation) ??
          InputImageRotation.rotation270deg;
      final quarter =
          rotation == InputImageRotation.rotation90deg ||
          rotation == InputImageRotation.rotation270deg;
      _upright = quarter ? Size(raw.height, raw.width) : raw;
    }
    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: raw,
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  Future<void> _onImage(CameraImage image) async {
    if (_busy || _done || !mounted) return;
    _busy = true;
    try {
      final input = _toInput(image);
      final size = _upright;
      if (input == null || size == null) return;
      final faces = await _detector.processImage(input);
      if (_done || !mounted) return;
      if (_frame++ % 2 == 0) {
        final mesh = await _meshDetector.processImage(input);
        _meshFace = mesh.isEmpty ? null : mesh.first;
      } else if (faces.isEmpty) {
        _meshFace = null;
      }
      final update = _engine.process(
        FaceFrame(
          faces: [
            for (final f in faces)
              FaceMetrics.fromFace(f, invertYaw: _mirroredStream),
          ],
          imageWidth: size.width,
          imageHeight: size.height,
          timestamp: _clock.elapsed,
        ),
      );
      if (kDebugMode && update.guidanceChanged) {
        debugPrint('[face] step ${update.stepIndex}: ${update.guidance.name}');
      }
      if (update.completedStep != null) HapticFeedback.selectionClick();
      if (update.failure != null) {
        _finish(LivenessOutcome.failed(update.failure));
        return;
      }
      if (update.flowCompleted) {
        await _capturePhoto();
        return;
      }
      if (mounted) {
        setState(() {
          _guidance = update.guidance;
          _stepIndex = update.stepIndex;
        });
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[face] frame error: $e');
    } finally {
      _busy = false;
    }
  }

  Future<void> _capturePhoto() async {
    final c = _camera;
    if (c == null || _done) return;
    if (mounted) setState(() => _guidance = FaceGuidance.capturing);
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
      final file = await c.takePicture();
      HapticFeedback.mediumImpact();
      if (mounted) setState(() => _captured = true);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      _finish(LivenessOutcome.passed(file.path));
    } catch (_) {
      _finish(
        const LivenessOutcome.failed(FaceDetectionFailureReason.captureError),
      );
    }
  }

  Future<void> _finish(LivenessOutcome outcome) async {
    if (_done) return;
    _done = true;
    // _flowTimer?.cancel(); // No timer to cancel
    // Dispose the camera session before popping so iOS doesn't freeze the
    // next camera session while the old one is still tearing down.
    final c = _camera;
    _camera = null;
    if (c != null) {
      try {
        if (c.value.isStreamingImages) await c.stopImageStream();
      } catch (_) {}
      await c.dispose();
    }
    if (kDebugMode) {
      debugPrint(
        '[face] ${outcome.passed ? 'passed' : 'failed: ${outcome.failure}'} '
        'steps ${_engine.results.length}/${widget.steps.length}, ${_engine.stats}',
      );
    }
    // Schedule the pop on the next frame so it never fires during the current
    // build/layout cycle, which causes the _dependents.isEmpty assertion.
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop(outcome);
      });
    }
  }

  String get _prompt {
    final steps = _engine.steps;
    final step = _stepIndex < steps.length ? steps[_stepIndex] : null;
    return switch (_guidance) {
      FaceGuidance.noFace => 'Place your face in the oval',
      FaceGuidance.multipleFaces => 'Only one face, please',
      FaceGuidance.faceChanged => 'Keep the same face in view',
      FaceGuidance.moveCloser ||
      FaceGuidance.comeCloser => 'Move a little closer',
      FaceGuidance.moveAway || FaceGuidance.goFarther => 'Move a little away',
      FaceGuidance.centerFace => 'Centre your face in the oval',
      FaceGuidance.keepHeadStraight => 'Keep your head straight',
      FaceGuidance.lookStraight => 'Look straight at the camera',
      FaceGuidance.openEyes => 'Open your eyes',
      FaceGuidance.relaxFace => 'Relax your face',
      FaceGuidance.holdStill => 'Hold still…',
      FaceGuidance.lookMoreUp => 'Look a bit higher',
      FaceGuidance.lookMoreDown => 'Look a bit lower',
      FaceGuidance.smileMore => 'Smile a bit more',
      FaceGuidance.blinkNormally => 'Blink normally',
      FaceGuidance.keepEyesClosed => 'Keep your eyes closed',
      FaceGuidance.blinkAgain => 'Blink again',
      FaceGuidance.suspiciousMovement => 'Move naturally',
      FaceGuidance.stepCompleted => 'Great!',
      FaceGuidance.capturing => _captured ? 'Done ✓' : 'Hold still, capturing…',
      _ => step?.title ?? 'Follow the prompt',
    };
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final size = MediaQuery.sizeOf(context);

    // Responsive oval sizing for all device sizes
    // Max width: 90% of screen width on small devices, capped at 400px for large devices
    final maxWidth = size.width > 600 ? 400.0 : size.width * 0.90;
    final ovalW = math.min(size.width * 0.74, maxWidth);

    // Calculate available height for oval (screen height minus chrome)
    // Chrome includes: title bar (~56px), step dots (~30px), step title (~50px),
    // prompt chip (~44px), helper text (~20px), spacing (~80px) = ~280px total
    final chromeHeight = 280.0;
    final availableHeight = math.max(0.0, size.height - chromeHeight);

    // Oval height: maintain aspect ratio (1.32) but respect available space
    // For larger devices, cap the height to prevent it from being too tall
    final idealOvalH = ovalW * 1.32;
    final maxOvalH = math.min(
      availableHeight * 0.85,
      600.0,
    ); // Max 600px height
    final ovalH = math.min(idealOvalH, maxOvalH);

    final steps = _engine.steps;
    final current = _stepIndex < steps.length ? steps[_stepIndex] : null;
    final okGuidance =
        _guidance.isPositive || _guidance == FaceGuidance.performStep;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Column(
            children: [
              // ── Title row ──
              Row(
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.black87,
                    ),
                    onPressed: () => _finish(
                      const LivenessOutcome.failed(
                        FaceDetectionFailureReason.cancelled,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      widget.title ?? 'Face verification',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
              const SizedBox(height: 8),

              // ── Step dots ──
              _StepDots(
                count: steps.length,
                index: _stepIndex,
                accent: widget.accent,
              ),
              const SizedBox(height: 10),

              // ── Step title — keyed by step index, not title text, to avoid
              //    duplicate-key errors when two steps share a title string ──
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, 0.25),
                      end: Offset.zero,
                    ).animate(a),
                    child: c,
                  ),
                ),
                child: Text(
                  current?.title ?? '',
                  // Key on the index so the switcher always animates between steps.
                  key: ValueKey(_stepIndex),
                  style: const TextStyle(
                    color: Colors.black,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // ── Camera oval — Expanded so it takes the remaining space
              //    without overflowing. The SizedBox is constrained to ovalH. ──
              Expanded(
                child: Center(
                  child: SizedBox(
                    width: ovalW + 24,
                    height: ovalH + 24,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AnimatedBuilder(
                          animation: _pulse,
                          builder: (_, _) => CustomPaint(
                            size: Size(ovalW + 24, ovalH + 24),
                            painter: _RingPainter(
                              color: _error != null
                                  ? Colors.red
                                  : (okGuidance
                                        ? widget.accent
                                        : const Color(0xFFCBD5E1)),
                              progress: steps.isEmpty
                                  ? 0
                                  : _engine.results.length / steps.length,
                              glow: okGuidance ? _pulse.value : 0,
                            ),
                          ),
                        ),
                        ClipOval(
                          child: SizedBox(
                            width: ovalW,
                            height: ovalH,
                            child: _captured
                                ? ColoredBox(
                                    color: const Color(0xFFF0FDF4),
                                    child: Center(
                                      child: TweenAnimationBuilder<double>(
                                        tween: Tween(begin: 0.3, end: 1),
                                        duration: const Duration(
                                          milliseconds: 500,
                                        ),
                                        curve: Curves.elasticOut,
                                        builder: (_, v, child) =>
                                            Transform.scale(
                                              scale: v,
                                              child: child,
                                            ),
                                        child: const Icon(
                                          Icons.check_circle_rounded,
                                          size: 96,
                                          color: Color(0xFF22C55E),
                                        ),
                                      ),
                                    ),
                                  )
                                : camera == null ||
                                      !camera.value.isInitialized ||
                                      _upright == null
                                ? const ColoredBox(
                                    color: Color(0xFFF1F5F9),
                                    child: Center(
                                      child:
                                          CircularProgressIndicator.adaptive(),
                                    ),
                                  )
                                : FittedBox(
                                    fit: BoxFit.cover,
                                    child: SizedBox(
                                      width: _upright!.width,
                                      height: _upright!.height,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          _rotatePreview
                                              ? RotatedBox(
                                                  quarterTurns: 1,
                                                  child: camera.buildPreview(),
                                                )
                                              : CameraPreview(camera),
                                          CustomPaint(
                                            painter: _MeshPainter(
                                              _meshFace,
                                              _upright!,
                                              widget.accent,
                                              mirror: !_mirroredStream,
                                            ),
                                          ),
                                          // Premium scanner effect
                                          if (okGuidance && !_captured)
                                            AnimatedBuilder(
                                              animation: _scanner,
                                              builder: (_, __) => CustomPaint(
                                                painter: _ScannerPainter(
                                                  progress: _scanner.value,
                                                  color: widget.accent,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // ── Prompt chip — keyed by prompt text; _error and _prompt never
              //    share the same string so there's no duplicate key risk ──
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Container(
                  key: ValueKey('${_error ?? _prompt}_$_stepIndex'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color:
                        (_error != null
                                ? Colors.red
                                : (okGuidance ? widget.accent : Colors.black))
                            .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _error ?? _prompt,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _error != null ? Colors.red : Colors.black87,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Good light · phone at eye level · one face only',
                style: TextStyle(color: Colors.black45, fontSize: 13),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Step dots ────────────────────────────────────────────────────────────────

class _StepDots extends StatelessWidget {
  const _StepDots({
    required this.count,
    required this.index,
    required this.accent,
  });
  final int count;
  final int index;
  final Color accent;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (var i = 0; i < count; i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: i == index ? 28 : 10,
          height: 10,
          decoration: BoxDecoration(
            color: i < index
                ? accent
                : (i == index
                      ? accent.withValues(alpha: 0.6)
                      : const Color(0xFFE2E8F0)),
            borderRadius: BorderRadius.circular(5),
          ),
        ),
    ],
  );
}

// ─── Ring painter ─────────────────────────────────────────────────────────────

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.color,
    required this.progress,
    required this.glow,
  });
  final Color color;
  final double progress;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(6, 6, size.width - 12, size.height - 12);
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = const Color(0xFFE2E8F0),
    );
    if (glow > 0) {
      canvas.drawOval(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..color = color.withValues(alpha: 0.25 + 0.35 * glow)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 6 * glow),
      );
    }
    if (progress > 0) {
      final path = Path()..addOval(rect);
      final metric = path.computeMetrics().first;
      final done = metric.extractPath(
        0,
        metric.length * progress.clamp(0.0, 1.0),
      );
      canvas.drawPath(
        done,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.progress != progress || old.glow != glow;
}

// ─── Mesh painter ─────────────────────────────────────────────────────────────

class _MeshPainter extends CustomPainter {
  _MeshPainter(this.face, this.image, this.color, {required this.mirror});
  final Face? face;
  final Size image;
  final Color color;
  final bool mirror;

  @override
  void paint(Canvas canvas, Size size) {
    final f = face;
    if (f == null) return;
    Offset p(math.Point<int> q) => Offset(
      mirror ? image.width - q.x.toDouble() : q.x.toDouble(),
      q.y.toDouble(),
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = image.width / 260
      ..color = color.withValues(alpha: 0.75);
    final web = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = image.width / 420
      ..color = Colors.white.withValues(alpha: 0.45);
    final dot = Paint()..color = Colors.white.withValues(alpha: 0.9);

    const closed = {
      FaceContourType.face,
      FaceContourType.leftEye,
      FaceContourType.rightEye,
    };
    for (final entry in f.contours.entries) {
      final pts = entry.value?.points;
      if (pts == null || pts.length < 2) continue;
      final path = Path()..moveTo(p(pts.first).dx, p(pts.first).dy);
      for (final q in pts.skip(1)) {
        path.lineTo(p(q).dx, p(q).dy);
      }
      if (closed.contains(entry.key)) path.close();
      canvas.drawPath(path, line);
      for (final q in pts) {
        canvas.drawCircle(p(q), image.width / 300, dot);
      }
    }
    final outline = f.contours[FaceContourType.face]?.points;
    final nose = f.contours[FaceContourType.noseBottom]?.points;
    if (outline != null && nose != null && nose.isNotEmpty) {
      final centre = p(nose[nose.length ~/ 2]);
      for (var i = 0; i < outline.length; i += 2) {
        canvas.drawLine(p(outline[i]), centre, web);
      }
    }
  }

  @override
  bool shouldRepaint(_MeshPainter old) => old.face != face;
}

// ─── Scanner painter (premium biometric scanning effect) ──────────────────────

class _ScannerPainter extends CustomPainter {
  _ScannerPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Vertical scanner line position (0.0 to 1.0)
    final y = size.height * progress;

    // Scanner line with gradient effect
    final scannerGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        color.withValues(alpha: 0.0),
        color.withValues(alpha: 0.6),
        color.withValues(alpha: 1.0),
        color.withValues(alpha: 0.6),
        color.withValues(alpha: 0.0),
      ],
      stops: const [0.0, 0.3, 0.5, 0.7, 1.0],
    );

    // Main scanner line
    final scannerRect = Rect.fromLTWH(0, y - 20, size.width, 40);
    final scannerPaint = Paint()
      ..shader = scannerGradient.createShader(scannerRect)
      ..style = PaintingStyle.fill;

    canvas.drawRect(scannerRect, scannerPaint);

    // Bright core line
    final corePaint = Paint()
      ..color = color.withValues(alpha: 0.9)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    canvas.drawLine(Offset(0, y), Offset(size.width, y), corePaint);

    // Glow effect
    final glowPaint = Paint()
      ..color = color.withValues(alpha: 0.3)
      ..strokeWidth = 6
      ..style = PaintingStyle.stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

    canvas.drawLine(Offset(0, y), Offset(size.width, y), glowPaint);

    // Scan wave effect (fading trail)
    for (var i = 0; i < 5; i++) {
      final trailY = y - (i * 15);
      if (trailY >= 0 && trailY <= size.height) {
        final trailPaint = Paint()
          ..color = color.withValues(alpha: 0.15 - (i * 0.03))
          ..strokeWidth = 1
          ..style = PaintingStyle.stroke;

        canvas.drawLine(
          Offset(0, trailY),
          Offset(size.width, trailY),
          trailPaint,
        );
      }
    }

    // Corner brackets (scanning frame)
    final bracketPaint = Paint()
      ..color = color.withValues(alpha: 0.4)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final bracketLength = size.width * 0.15;

    // Top-left bracket
    canvas.drawLine(Offset(0, 0), Offset(bracketLength, 0), bracketPaint);
    canvas.drawLine(Offset(0, 0), Offset(0, bracketLength), bracketPaint);

    // Top-right bracket
    canvas.drawLine(
      Offset(size.width - bracketLength, 0),
      Offset(size.width, 0),
      bracketPaint,
    );
    canvas.drawLine(
      Offset(size.width, 0),
      Offset(size.width, bracketLength),
      bracketPaint,
    );

    // Bottom-left bracket
    canvas.drawLine(
      Offset(0, size.height),
      Offset(bracketLength, size.height),
      bracketPaint,
    );
    canvas.drawLine(
      Offset(0, size.height - bracketLength),
      Offset(0, size.height),
      bracketPaint,
    );

    // Bottom-right bracket
    canvas.drawLine(
      Offset(size.width - bracketLength, size.height),
      Offset(size.width, size.height),
      bracketPaint,
    );
    canvas.drawLine(
      Offset(size.width, size.height - bracketLength),
      Offset(size.width, size.height),
      bracketPaint,
    );

    // Grid overlay for tech effect
    final gridPaint = Paint()
      ..color = color.withValues(alpha: 0.08)
      ..strokeWidth = 0.5
      ..style = PaintingStyle.stroke;

    // Horizontal grid lines
    for (var i = 0; i <= 10; i++) {
      final gridY = (size.height / 10) * i;
      canvas.drawLine(Offset(0, gridY), Offset(size.width, gridY), gridPaint);
    }

    // Vertical grid lines
    for (var i = 0; i <= 10; i++) {
      final gridX = (size.width / 10) * i;
      canvas.drawLine(Offset(gridX, 0), Offset(gridX, size.height), gridPaint);
    }
  }

  @override
  bool shouldRepaint(_ScannerPainter old) => old.progress != progress;
}
