import 'package:flutter/foundation.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';

/// One error type for the UI. `message` is safe to show to the user.
class AppException implements Exception {
  const AppException(
    this.message, {
    this.code = 'unknown',
    this.retryAfterSeconds,
    this.cause,
    this.detailCode,
  });

  final String message;
  final String code;
  final int? retryAfterSeconds;
  final Object? cause;

  /// A machine code the function sent in `details.code` (MESSAGES_CONTACTS_ONLY, PIN_LOCKED...).
  final String? detailCode;

  bool get isNetwork => code == 'unavailable' || code == 'network';
  bool get isPermission => code == 'permission-denied';

  /// Map Firebase/Functions errors to friendly copy. Callable errors already
  /// carry user-facing messages written in the functions.
  factory AppException.from(Object error) {
    if (error is AppException) return error;
    if (error is FirebaseFunctionsException) {
      final details = error.details;
      final retry = details is Map
          ? (details['retryAfterSeconds'] as num?)?.toInt()
          : null;
      final message = switch (error.code) {
        'unavailable' || 'deadline-exceeded'
            when (error.message ?? '').isEmpty =>
          'The server is not reachable. Check your connection and try again.',
        'internal' => 'Something went wrong on our side. Please try again.',
        _ => error.message ?? 'Something went wrong. Please try again.',
      };
      return AppException(
        message,
        code: error.code,
        retryAfterSeconds: retry,
        cause: error,
        detailCode: details is Map ? details['code'] as String? : null,
      );
    }
    if (error is FirebaseException) {
      debugPrint(
        '[AppException] FirebaseException: code=${error.code}, message=${error.message}',
      );
      return AppException(
        switch (error.code) {
          'permission-denied' => 'You do not have permission to do that.',
          'unavailable' =>
            'You are offline. Changes will sync when you reconnect.',
          'not-found' => 'This item no longer exists.',
          'unauthenticated' => 'Your session has ended. Please sign in again.',
          _ => error.message ?? 'Something went wrong. Please try again.',
        },
        code: error.code,
        cause: error,
      );
    }
    final text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup')) {
      return AppException(
        'No internet connection.',
        code: 'network',
        cause: error,
      );
    }
    // Log unrecognised errors so they appear in the console.
    debugPrint('[AppException] Unrecognised error: $error (${error.runtimeType})');
    return AppException(
      'Something went wrong. Please try again.',
      cause: error,
    );
  }

  @override
  String toString() => 'AppException($code): $message';
}
