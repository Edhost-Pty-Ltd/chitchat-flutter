import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:animated_face_detection/animated_face_detection.dart';
import 'package:face_recognition_flutter/face_recognition_flutter.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/face_liveness_page.dart';
import 'face_api.dart';

/// Why a capture did not produce a usable face.
class FaceCaptureException implements Exception {
  const FaceCaptureException(this.message, {this.cancelled = false});
  final String message;
  final bool cancelled;
  @override
  String toString() => message;
}

/// A selfie that passed the animated liveness challenge, with its FaceAISDK feature.
class LiveCapture {
  const LiveCapture({required this.feature, required this.imageBase64});
  final String feature;
  final String imageBase64;
}

/// Liveness on the phone with animated_face_detection (anti-spoofing: random
/// movements, one tracked face from start to end, blink hysteresis, jump
/// rejection), then FaceAISDK turns the final frontal selfie into the
/// 1024-char feature the Django service expects. The match itself is always
/// made by the server (InsightFace on the photo).
class FaceCapture {
  FaceCapture({Random? random}) : _random = random ?? Random.secure();
  final Random _random;
  static bool _configured = false;

  static const _motions = [
    RecognitionStep.blink,
    RecognitionStep.smile,
    RecognitionStep.turnLeft,
    RecognitionStep.turnRight,
    RecognitionStep.nodUp,
  ];

  static void _configureOnce() {
    if (_configured) return;
    AnimatedFaceDetection.instance.configure(
      thresholds: const [
        BlinkDetectionThreshold(),
        SmileDetectionThreshold(),
        // The package asks for 45° by default (50° to the right), more than
        // most people turn while looking at a phone held at eye level, and
        // past ~35° the detector's yaw gets unreliable. 25° is a clear,
        // deliberate turn in either direction.
        HeadTurnDetectionThreshold(rotationAngle: 25),
        NodDetectionThreshold(),
        HoldStillDetectionThreshold(),
      ],
      displayLines: false,
      displayDots: false,
    );
    _configured = true;
  }

  /// [motions] random movements (RN used 2), then "look at the camera" so the
  /// photo the server matches is frontal.
  Future<LiveCapture> capture(
    BuildContext context, {
    required int motions,
    required Color accent,
    required bool dark,
    String? title,
  }) async {
    _configureOnce();
    final picked = [..._motions]..shuffle(_random);
    final steps = [
      for (final s in picked.take(motions))
        RecognitionStepItem(step: s, title: englishStepTitles[s]!),
      RecognitionStepItem(
        step: RecognitionStep.lookStraight,
        title: englishStepTitles[RecognitionStep.lookStraight]!,
      ),
    ];
    final outcome = await Navigator.of(context, rootNavigator: true).push<LivenessOutcome>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => FaceLivenessPage(steps: steps, accent: accent, title: title),
      ),
    );
    final failure = outcome?.failure ?? (outcome == null ? FaceDetectionFailureReason.cancelled : null);
    if (outcome == null || !outcome.passed) {
      throw FaceCaptureException(_failureCopy(failure), cancelled: failure == FaceDetectionFailureReason.cancelled);
    }

    final path = outcome.photoPath!;
    try {
      final imageBase64 = await _jpegBase64(path);
      final feature = await _extractFeature(imageBase64);
      return LiveCapture(feature: feature, imageBase64: imageBase64);
    } finally {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  /// Downscaled JPEG (≤1280 px, well under Django's 8 MB cap) as base64.
  Future<String> _jpegBase64(String path) async {
    final bytes = await FlutterImageCompress.compressWithFile(
      path,
      minWidth: 1280,
      minHeight: 1280,
      quality: 88,
    );
    final data = bytes ?? await File(path).readAsBytes();
    return base64Encode(data);
  }

  /// FaceAISDK feature for the photo. The SDK keeps a local copy under the
  /// id, so a throwaway id is used and removed again.
  Future<String> _extractFeature(String imageBase64) async {
    final tempId = 'live_${DateTime.now().microsecondsSinceEpoch}';
    try {
      final r = await FaceRecognitionFlutter.addFaceBySDKImage(
        faceId: tempId,
        imageBase64: imageBase64,
      );
      final feature = r.faceFeature;
      if (r.code != FaceRecognitionResultCode.verifySuccess ||
          !isValidFaceFeature(feature)) {
        throw const FaceCaptureException(
          'The captured face could not be processed. Please try again in good, even light.',
        );
      }
      return feature!;
    } finally {
      try {
        await FaceRecognitionFlutter.deleteFaceFeature(tempId);
      } catch (_) {}
    }
  }

  /// FaceAISDK similarity of two features (0..1).
  Future<double> similarity(String a, String b) async {
    final r = await FaceRecognitionFlutter.compareFaceFeatures(
      feature1: a,
      feature2: b,
    );
    if (!r.isSuccess || r.similarity == null) {
      throw FaceCaptureException(
        r.message ?? 'The two scans could not be compared. Please start again.',
      );
    }
    return r.similarity!;
  }

  static String _failureCopy(FaceDetectionFailureReason? reason) =>
      switch (reason) {
        FaceDetectionFailureReason.cancelled =>
          'Face verification was cancelled',
        FaceDetectionFailureReason.timeout ||
        FaceDetectionFailureReason.flowTimeout ||
        FaceDetectionFailureReason.stepTimeout =>
          'The movement challenge timed out. Follow each prompt and try again.',
        FaceDetectionFailureReason.multipleFaces =>
          'Only one face can be visible during verification.',
        FaceDetectionFailureReason.faceLost ||
        FaceDetectionFailureReason.faceChanged => 'The camera lost your face during the check. Keep your face in the circle and try again.',
        FaceDetectionFailureReason.cameraError ||
        FaceDetectionFailureReason.captureError =>
          'The camera could not be opened. Allow camera access and try again.',
        _ => 'The camera did not return a face image. Please try again.',
      };
}
