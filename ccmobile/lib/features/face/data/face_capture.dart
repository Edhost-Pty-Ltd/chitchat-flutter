import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:face_recognition_flutter/face_recognition_flutter.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/face_liveness_page.dart';
import 'face_api.dart';
import 'liveness_engine.dart';

/// Why a capture did not produce a usable face.
class FaceCaptureException implements Exception {
  const FaceCaptureException(this.message, {this.cancelled = false});
  final String message;
  final bool cancelled;
  @override
  String toString() => message;
}

/// A selfie that passed the liveness challenge, with its FaceAISDK feature.
/// [feature] is the 1024-char string Django requires for face_feature.
/// [imageBase64] is sent as face_image for InsightFace on the server.
class LiveCapture {
  const LiveCapture({required this.feature, required this.imageBase64});
  final String feature;
  final String imageBase64;
}

/// Step-based liveness using our own ML Kit engine (no mesh, works on all
/// devices), then FaceAISDK extracts the 1024-char feature Django requires.
class FaceCapture {
  FaceCapture({Random? random}) : _random = random ?? Random.secure();
  final Random _random;

  static const _motions = [
    RecognitionStep.blink,
    RecognitionStep.smile,
    RecognitionStep.turnLeft,
    RecognitionStep.turnRight,
    RecognitionStep.nodUp,
  ];

  /// [motions] random liveness steps — the liveness page captures the photo,
  /// then FaceAISDK extracts the feature from it.
  Future<LiveCapture> capture(
    BuildContext context, {
    required int motions,
    required Color accent,
    required bool dark,
    String? title,
  }) async {
    final picked = [..._motions]..shuffle(_random);
    final steps = [
      for (final s in picked.take(motions))
        RecognitionStepItem(step: s, title: englishStepTitles[s]!),
    ];

    final outcome = await Navigator.of(context, rootNavigator: true)
        .push<LivenessOutcome>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) =>
                FaceLivenessPage(steps: steps, accent: accent, title: title),
          ),
        );

    final failure =
        outcome?.failure ??
        (outcome == null ? FaceDetectionFailureReason.cancelled : null);
    if (outcome == null || !outcome.passed) {
      throw FaceCaptureException(
        _failureCopy(failure),
        cancelled: failure == FaceDetectionFailureReason.cancelled,
      );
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

  /// Downscaled JPEG (≤1280 px) as base64 — same as the original.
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

  /// FaceAISDK 1024-char feature — exactly what Django's face_feature field
  /// requires. Uses a throwaway id and deletes it after extraction.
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

  /// FaceAISDK cosine similarity of two 1024-char features (0..1).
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
