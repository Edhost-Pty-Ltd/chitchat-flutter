import 'package:flutter/foundation.dart';

/// Which OS the app runs on, safe on the web. `dart:io` Platform.isIOS and
/// friends throw in a browser; these read Flutter's target platform instead
/// and are false on the web (where that reports the browser's OS).
abstract final class PlatformInfo {
  static bool get isWeb => kIsWeb;
  static bool get isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static bool get isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// `ios`, `android` or `web`, as the backend stores it.
  static String get name => kIsWeb ? 'web' : (isIOS ? 'ios' : 'android');
}
