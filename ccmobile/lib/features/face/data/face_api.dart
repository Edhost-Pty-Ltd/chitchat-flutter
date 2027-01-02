import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_env.dart';
import '../../../core/firebase/firebase_providers.dart';

/// Length of a FaceAISDK feature string (Django FACE_FEATURE_LENGTH).
const kFaceFeatureLength = 1024;

bool isValidFaceFeature(String? f) =>
    f != null && f.length == kFaceFeatureLength;

class FaceStatus {
  const FaceStatus({required this.enrolled, required this.locked});
  final bool enrolled;
  final bool locked;
}

/// Outcome of POST /api/face/verify-login/.
sealed class LoginVerifyResult {
  const LoginVerifyResult();
}

class FaceMatched extends LoginVerifyResult {
  const FaceMatched(this.receipt);
  final String receipt;
}

class FaceNotMatched extends LoginVerifyResult {
  const FaceNotMatched();
}

class FaceApiError extends LoginVerifyResult implements Exception {
  const FaceApiError(this.error, {this.status = 0, this.hint});

  /// Django error code (bad_feature, liveness_failed, not_enrolled, locked, ...).
  final String error;
  final int status;
  final String? hint;

  @override
  String toString() => 'FaceApiError($error, $status)';
}

/// One live capture, ready to send: the photo (base64 JPEG) the server runs
/// InsightFace on. [feature] is kept for backward API compatibility but is
/// intentionally empty when using the pure-ML-Kit capture path.
class LiveFace {
  const LiveFace({
    required this.feature,
    required this.imageBase64,
    required this.livenessCode,
    this.livenessScore = 0,
  });
  final String feature;
  final String imageBase64;

  /// FaceAISDK verdict codes the server accepts: 1 (live and matched the
  /// just-enrolled face) or 10 (all liveness steps passed). Send 10 for
  /// every capture from the new ML-Kit path.
  final int livenessCode;

  /// Step-based check reports no numeric score; 0 means "not reported".
  final double livenessScore;
}

/// Client for the existing Django face service, same requests as the RN app
/// (react-native/src/api/faceApi.ts). Authenticated with the Firebase ID
/// token; the account and the sign-in time come from that token.
class FaceApi {
  FaceApi(this._auth)
    : _dio = Dio(
        BaseOptions(
          baseUrl: AppEnv.faceApiUrl,
          connectTimeout: const Duration(seconds: 40),
          // InsightFace runs on every request; RN allowed 90 s.
          receiveTimeout: const Duration(seconds: 100),
          sendTimeout: const Duration(seconds: 90),
          contentType: Headers.jsonContentType,
          // Error bodies carry the reason; read them instead of throwing.
          validateStatus: (_) => true,
        ),
      );

  final FirebaseAuth _auth;
  final Dio _dio;

  /// Version label sent as sdk_version (stored with the reference).
  /// Django keeps the first 32 characters.
  static const sdkVersion = 'faceai-flutter-2.1.1+afd-0.3.0';

  Future<Options> _authed() async {
    final token = await _auth.currentUser?.getIdToken();
    if (token == null) throw const FaceApiError('not_signed_in');
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  Future<Response<dynamic>> _send(
    Future<Response<dynamic>> Function(Options o) run,
  ) async {
    try {
      return await run(await _authed());
    } on DioException catch (e) {
      throw FaceApiError('service_unavailable', hint: e.message);
    }
  }

  Map<String, dynamic> _body(Response<dynamic> r) =>
      r.data is Map ? Map<String, dynamic>.from(r.data as Map) : const {};

  void _log(String endpoint, Response<dynamic> r) {
    debugPrint('[FaceApi] $endpoint → ${r.statusCode}: ${r.data}');
  }

  /// GET /api/face/status/ — whether this account has a face registered.
  Future<FaceStatus> status() async {
    final r = await _send((o) => _dio.get('/api/face/status/', options: o));
    final b = _body(r);
    if (r.statusCode != 200) {
      throw FaceApiError(
        b['error'] as String? ?? 'status_failed',
        status: r.statusCode ?? 0,
      );
    }
    return FaceStatus(
      enrolled: b['enrolled'] == true,
      locked: b['locked'] == true,
    );
  }

  /// POST /api/face/enroll/ — store the reference for an account with no face
  /// yet (RN recovery mode "Set up my face"). Needs a code-1 verdict.
  Future<void> enroll({
    required String referenceFeature,
    required LiveFace verified,
  }) async {
    final r = await _send(
      (o) => _dio.post(
        '/api/face/enroll/',
        options: o,
        data: {
          'face_feature': referenceFeature,
          'liveness_score': verified.livenessScore,
          'liveness_code': verified.livenessCode,
          'sdk_version': sdkVersion,
          'face_image': verified.imageBase64,
        },
      ),
    );
    final b = _body(r);
    _log('enroll', r);
    if (r.statusCode == 201 && b['ok'] == true) return;
    throw FaceApiError(
      b['error'] as String? ?? 'enrollment_failed',
      status: r.statusCode ?? 0,
      hint: b['hint'] as String?,
    );
  }

  /// POST /api/face/admin-register/ — a business manager enrolls an agent's
  /// face in person, under the one-time grant from addBusinessAgent /
  /// requestAgentFaceGrant. Returns Django's completion receipt.
  Future<String> adminRegisterAgent({
    required String grant,
    required String faceFeature,
  }) async {
    final r = await _send(
      (o) => _dio.post(
        '/api/face/admin-register/',
        options: o,
        data: {'grant': grant, 'face_feature': faceFeature},
      ),
    );
    final b = _body(r);
    if (r.statusCode == 201 && b['ok'] == true && b['receipt'] is String) {
      return b['receipt'] as String;
    }
    throw FaceApiError(
      b['error'] as String? ?? 'agent_enrollment_failed',
      status: r.statusCode ?? 0,
      hint: b['hint'] as String?,
    );
  }

  /// POST /api/face/verify-login/ — the server matches the live face against
  /// the stored reference and, on a match, signs a receipt for this sign-in.
  Future<LoginVerifyResult> verifyLogin(LiveFace live) async {
    final r = await _send(
      (o) => _dio.post(
        '/api/face/verify-login/',
        options: o,
        data: {
          'face_feature': live.feature,
          'liveness_score': live.livenessScore,
          'liveness_code': live.livenessCode,
          'face_image': live.imageBase64,
        },
      ),
    );
    final b = _body(r);
    _log('verify-login', r);
    final ok =
        (r.statusCode ?? 0) >= 200 &&
        (r.statusCode ?? 0) < 300 &&
        b['ok'] == true;
    if (ok && b['matched'] == true && b['receipt'] is String) {
      return FaceMatched(b['receipt'] as String);
    }
    if (ok && b['matched'] == false) return const FaceNotMatched();
    return FaceApiError(
      b['error'] as String? ?? 'verification_failed',
      status: r.statusCode ?? 0,
      hint: b['hint'] as String?,
    );
  }
}

final faceApiProvider = Provider<FaceApi>(
  (ref) => FaceApi(ref.watch(firebaseAuthProvider)),
);

/// User-facing copy for Django error codes (RN FaceEnrollmentScreen SERVER_ERROR_COPY).
const faceServerErrorCopy = <String, String>{
  'bad_feature': 'The face reference was incomplete. Please repeat the scan.',
  'liveness_rejected': 'The secure service did not accept the anti-spoofing result. Please repeat the live check.',
  'receipt_not_configured':
      'Secure registration is temporarily unavailable. Contact support.',
  'service_unavailable': 'The face service is temporarily unavailable. Check your connection and retry.',
  'no_face_detected': 'The secure service could not find one clear face in the capture. Face the camera in even light and scan again.',
  'arcface_failed': 'The captured face could not be processed. Scan again in good, even light.',
  'liveness_failed':
      'The live check was not accepted. Please try again in good, even light.',
  'not_enrolled': 'No face is registered for this account. Contact support.',
  'locked':
      'Too many failed face checks. Contact support to unlock your account.',
  'reference_unreadable':
      'Your stored face reference is unavailable. Contact support.',
  'auth_time_missing': 'Your sign-in could not be confirmed. Sign in again.',
  'insightface_unavailable':
      'The face service is still starting. Try again in a moment.',
  'companion_not_allowed': 'Face verification is done on your primary phone.',
};
