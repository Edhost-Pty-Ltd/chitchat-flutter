import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Crashlytics has no web SDK: on the web errors go to the browser console.
Future<void> reportError(Object error, StackTrace? stack, {String? reason}) async {
  if (kIsWeb) {
    debugPrint('[error] ${reason ?? ''} $error');
    return;
  }
  await FirebaseCrashlytics.instance.recordError(error, stack, reason: reason);
}
