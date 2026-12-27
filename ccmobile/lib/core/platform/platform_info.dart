import 'package:flutter/foundation.dart';

/// Which OS the app runs on, safe on the web. `dart:io` Platform.isIOS and
/// friends throw in a browser; these read Flutter's target platform instead
/// and are false on the web (where that reports the browser's OS).
abstract final class PlatformInfo {
  static bool get isWeb => kIsWeb;
  static bool get isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static bool get isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get isMacOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
  static bool get isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  static bool get isLinux => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  /// Windows and Linux: plugins that only ship Android/iOS/macOS code
  /// (photo_manager, open_filex, flutter_image_compress, Crashlytics,
  /// cloud_functions) are missing; the app uses a fallback.
  static bool get lacksApplePlugins => isWindows || isLinux;

  /// No native call screen or pushes here (the CallKit plugin only supports
  /// Android and iOS; desktop and web): incoming calls ring inside the open app instead.
  static bool get isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  static bool get ringsInApp => kIsWeb || isDesktop;

  /// Web and desktop are companions of a phone (like WhatsApp Desktop): they
  /// only sign in by scanning the QR code with the phone app.
  static bool get isCompanion => kIsWeb || isDesktop;

  /// `ios`, `android` or `web`, as the backend stores it.
  static String get name => kIsWeb ? 'web' : (isIOS ? 'ios' : 'android');
}
