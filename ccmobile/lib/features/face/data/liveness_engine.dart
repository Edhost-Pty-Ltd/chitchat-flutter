// ignore_for_file: constant_identifier_names
import 'dart:math' as math;

import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

// ─── Public types that face_liveness_page.dart consumed from
//     animated_face_detection. The names and semantics are identical so the
//     page needs zero changes beyond swapping its import. ───────────────────

/// The liveness steps the user may be asked to perform.
enum RecognitionStep {
  blink,
  smile,
  turnLeft,
  turnRight,
  nodUp,
  lookStraight,
}

/// Human-readable English titles for each step (matches the old package).
const englishStepTitles = <RecognitionStep, String>{
  RecognitionStep.blink: 'Blink',
  RecognitionStep.smile: 'Smile',
  RecognitionStep.turnLeft: 'Turn left',
  RecognitionStep.turnRight: 'Turn right',
  RecognitionStep.nodUp: 'Nod up',
  RecognitionStep.lookStraight: 'Look straight',
};

/// One step in the challenge sequence.
class RecognitionStepItem {
  const RecognitionStepItem({required this.step, required this.title});
  final RecognitionStep step;
  final String title;
}

/// Why the liveness check failed (mirrors the old package enum).
enum FaceDetectionFailureReason {
  cancelled,
  timeout,
  flowTimeout,
  stepTimeout,
  multipleFaces,
  faceLost,
  faceChanged,
  cameraError,
  captureError,
  unknown,
}

/// Guidance hints shown above the camera oval.
enum FaceGuidance {
  noFace,
  multipleFaces,
  faceChanged,
  moveCloser,
  comeCloser,
  moveAway,
  goFarther,
  centerFace,
  keepHeadStraight,
  lookStraight,
  openEyes,
  relaxFace,
  holdStill,
  lookMoreUp,
  lookMoreDown,
  smileMore,
  blinkNormally,
  keepEyesClosed,
  blinkAgain,
  suspiciousMovement,
  stepCompleted,
  capturing,
  performStep,
}

extension FaceGuidanceX on FaceGuidance {
  bool get isPositive => this == FaceGuidance.stepCompleted ||
      this == FaceGuidance.holdStill ||
      this == FaceGuidance.performStep ||
      this == FaceGuidance.capturing;
}

// ─── Per-frame face metrics extracted from ML Kit ────────────────────────────

class FaceMetrics {
  const FaceMetrics({
    required this.yaw,
    required this.pitch,
    required this.roll,
    required this.leftEyeOpen,
    required this.rightEyeOpen,
    required this.smilingProb,
    required this.boundingBox,
    required this.trackingId,
  });

  final double yaw;    // positive = looking right
  final double pitch;  // positive = looking up
  final double roll;
  final double leftEyeOpen;   // 0..1
  final double rightEyeOpen;  // 0..1
  final double smilingProb;   // 0..1
  final math.Rectangle<int> boundingBox;
  final int? trackingId;

  factory FaceMetrics.fromFace(Face f, {bool invertYaw = false}) {
    final yaw = (f.headEulerAngleY ?? 0.0) * (invertYaw ? -1 : 1);
    return FaceMetrics(
      yaw: yaw,
      pitch: f.headEulerAngleX ?? 0.0,
      roll: f.headEulerAngleZ ?? 0.0,
      leftEyeOpen: f.leftEyeOpenProbability ?? 1.0,
      rightEyeOpen: f.rightEyeOpenProbability ?? 1.0,
      smilingProb: f.smilingProbability ?? 0.0,
      boundingBox: math.Rectangle(
        f.boundingBox.left.round(),
        f.boundingBox.top.round(),
        f.boundingBox.width.round(),
        f.boundingBox.height.round(),
      ),
      trackingId: f.trackingId,
    );
  }
}

/// One frame handed to the engine.
class FaceFrame {
  const FaceFrame({
    required this.faces,
    required this.imageWidth,
    required this.imageHeight,
    required this.timestamp,
  });
  final List<FaceMetrics> faces;
  final double imageWidth;
  final double imageHeight;
  final Duration timestamp;
}

// ─── Engine result ────────────────────────────────────────────────────────────

class EngineUpdate {
  const EngineUpdate({
    required this.guidance,
    required this.stepIndex,
    required this.guidanceChanged,
    this.completedStep,
    this.failure,
    this.flowCompleted = false,
  });
  final FaceGuidance guidance;
  final int stepIndex;
  final bool guidanceChanged;
  final RecognitionStep? completedStep;
  final FaceDetectionFailureReason? failure;
  final bool flowCompleted;
}

// ─── Liveness engine ─────────────────────────────────────────────────────────

/// Step-based liveness engine that detects blink, smile, head-turn, nod and
/// look-straight using raw ML Kit probabilities.  No mesh, no native SDK —
/// just numbers from the face detector.
class LivenessEngine {
  LivenessEngine({
    required List<RecognitionStepItem> steps,
  }) : _steps = steps;

  final List<RecognitionStepItem> _steps;
  final _results = <RecognitionStep>[];

  int _stepIndex = 0;
  FaceGuidance _guidance = FaceGuidance.noFace;
  int? _lastTrackingId;
  Duration? _stepStartedAt;

  // Per-step completion tracking
  bool _blinkDown = false;      // eye-close phase of blink
  bool _nodUpSeen = false;      // pitch exceeded threshold once
  int _holdFrames = 0;          // consecutive centred+straight frames

  // Thresholds tuned conservatively so they work on all devices:
  static const _minFaceRatio = 0.08;   // face area / image area
  static const _maxFaceRatio = 0.90;
  static const _yawThreshold = 20.0;   // degrees for a deliberate turn
  static const _pitchThreshold = 12.0; // degrees for a nod
  static const _smileProb = 0.72;
  static const _eyeCloseProb = 0.25;   // "closed" threshold
  static const _eyeOpenProb = 0.70;    // "open" threshold after a close
  static const _centredYaw = 12.0;     // within this = looking straight
  static const _centredPitch = 10.0;
  static const _holdFramesNeeded = 4;  // for lookStraight capture gate

  List<RecognitionStepItem> get steps => _steps;
  List<RecognitionStep> get results => List.unmodifiable(_results);
  String get stats => 'steps ${_results.length}/${_steps.length}';

  /// Feed one camera frame; returns what changed.
  EngineUpdate process(FaceFrame frame) {
    final prev = _guidance;

    // ── No face ──
    if (frame.faces.isEmpty) {
      _holdFrames = 0;
      return _emit(FaceGuidance.noFace, prev);
    }

    // ── Multiple faces ──
    if (frame.faces.length > 1) {
      _holdFrames = 0;
      return _emit(FaceGuidance.multipleFaces, prev);
    }

    final face = frame.faces.first;

    // ── Face identity changed (tracking id jumped) ──
    if (_lastTrackingId != null &&
        face.trackingId != null &&
        face.trackingId != _lastTrackingId) {
      _holdFrames = 0;
      return _emit(FaceGuidance.faceChanged, prev);
    }
    _lastTrackingId = face.trackingId;

    // ── Size / proximity check ──
    final imageArea = frame.imageWidth * frame.imageHeight;
    final faceArea = face.boundingBox.width * face.boundingBox.height;
    final ratio = imageArea > 0 ? faceArea / imageArea : 0;
    if (ratio < _minFaceRatio) {
      _holdFrames = 0;
      return _emit(FaceGuidance.moveCloser, prev);
    }
    if (ratio > _maxFaceRatio) {
      _holdFrames = 0;
      return _emit(FaceGuidance.moveAway, prev);
    }

    // ── All steps done: gate on a few straight-ahead frames before capture ──
    if (_stepIndex >= _steps.length) {
      final straight = face.yaw.abs() < _centredYaw &&
          face.pitch.abs() < _centredPitch;
      if (straight) {
        _holdFrames++;
        if (_holdFrames >= _holdFramesNeeded) {
          return EngineUpdate(
            guidance: FaceGuidance.capturing,
            stepIndex: _stepIndex,
            guidanceChanged: prev != FaceGuidance.capturing,
            flowCompleted: true,
          );
        }
        return _emit(FaceGuidance.holdStill, prev);
      } else {
        _holdFrames = 0;
        return _emit(FaceGuidance.lookStraight, prev);
      }
    }

    // ── Active step ──
    _stepStartedAt ??= frame.timestamp;
    final step = _steps[_stepIndex].step;
    final done = _checkStep(step, face);

    if (done) {
      _results.add(step);
      _stepIndex++;
      _blinkDown = false;
      _nodUpSeen = false;
      _holdFrames = 0;
      _stepStartedAt = null;
      _lastTrackingId = null; // allow tracking id to reset between steps

      final completed = step;
      if (_stepIndex >= _steps.length) {
        return EngineUpdate(
          guidance: FaceGuidance.stepCompleted,
          stepIndex: _stepIndex,
          guidanceChanged: true,
          completedStep: completed,
        );
      }
      return EngineUpdate(
        guidance: FaceGuidance.stepCompleted,
        stepIndex: _stepIndex,
        guidanceChanged: true,
        completedStep: completed,
      );
    }

    // Show guidance for the current step
    final hint = _hintForStep(step, face);
    return _emit(hint, prev);
  }

  bool _checkStep(RecognitionStep step, FaceMetrics face) {
    switch (step) {
      case RecognitionStep.blink:
        // Two-phase: eyes close → eyes open
        final bothClosed = face.leftEyeOpen < _eyeCloseProb &&
            face.rightEyeOpen < _eyeCloseProb;
        final bothOpen = face.leftEyeOpen > _eyeOpenProb &&
            face.rightEyeOpen > _eyeOpenProb;
        if (!_blinkDown && bothClosed) _blinkDown = true;
        if (_blinkDown && bothOpen) return true;
        return false;

      case RecognitionStep.smile:
        return face.smilingProb > _smileProb;

      case RecognitionStep.turnLeft:
        // On iOS the front camera stream is mirrored, so "turn left" in the
        // mirror means a positive yaw (looking right relative to world).
        return face.yaw > _yawThreshold;

      case RecognitionStep.turnRight:
        return face.yaw < -_yawThreshold;

      case RecognitionStep.nodUp:
        // Look up then back to neutral
        if (face.pitch > _pitchThreshold) _nodUpSeen = true;
        return _nodUpSeen && face.pitch.abs() < _pitchThreshold / 2;

      case RecognitionStep.lookStraight:
        return face.yaw.abs() < _centredYaw &&
            face.pitch.abs() < _centredPitch;
    }
  }

  FaceGuidance _hintForStep(RecognitionStep step, FaceMetrics face) {
    switch (step) {
      case RecognitionStep.blink:
        if (_blinkDown) return FaceGuidance.keepEyesClosed;
        return FaceGuidance.blinkNormally;
      case RecognitionStep.smile:
        return FaceGuidance.smileMore;
      case RecognitionStep.turnLeft:
        return FaceGuidance.performStep;
      case RecognitionStep.turnRight:
        return FaceGuidance.performStep;
      case RecognitionStep.nodUp:
        return _nodUpSeen ? FaceGuidance.lookStraight : FaceGuidance.lookMoreUp;
      case RecognitionStep.lookStraight:
        return FaceGuidance.lookStraight;
    }
  }

  EngineUpdate _emit(FaceGuidance g, FaceGuidance prev) => EngineUpdate(
        guidance: g,
        stepIndex: _stepIndex,
        guidanceChanged: g != prev,
      );
}
