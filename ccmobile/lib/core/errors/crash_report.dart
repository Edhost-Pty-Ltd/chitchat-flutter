import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../platform/platform_info.dart';

/// Crashlytics has no web or Windows/Linux SDK (and is not set up on desktop):
/// there errors go to the console.
Future<void> reportError(Object error, StackTrace? stack, {String? reason}) async {
  if (kIsWeb || PlatformInfo.isDesktop) {
    debugPrint('[error] ${reason ?? ''} $error');
    return;
  }
  await FirebaseCrashlytics.instance.recordError(error, stack, reason: reason);
}
