import 'package:flutter/services.dart';
import '../../../core/platform/platform_info.dart';

/// An alternate launcher icon. [id] matches the native side
/// (AppDelegate.swift AppIconChannel, MainActivity.kt activity-aliases).
class AppIconChoice {
  const AppIconChoice(this.id, this.name, this.note);
  final String id;
  final String name;
  final String note;

  static const all = [
    AppIconChoice('default', 'Neon', 'The classic ChitChat glow'),
    AppIconChoice('dark', 'Midnight', 'Deeper blacks, calmer glow'),
    AppIconChoice('gradient', 'Sunset', 'Violet to coral'),
    AppIconChoice('mono', 'Mono', 'Black and white'),
    AppIconChoice('classic', 'Daylight', 'Light background'),
  ];
}

/// Talks to the native 'chitchat/app_icon' channel. Phones only.
class AppIconService {
  const AppIconService();
  static const _channel = MethodChannel('chitchat/app_icon');

  bool get available => PlatformInfo.isIOS || PlatformInfo.isAndroid;

  Future<bool> supported() async {
    if (!available) return false;
    try {
      return await _channel.invokeMethod<bool>('supported') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<String> current() async {
    try {
      return await _channel.invokeMethod<String>('current') ?? 'default';
    } catch (_) {
      return 'default';
    }
  }

  Future<void> set(String id) => _channel.invokeMethod<void>('set', {'id': id});
}
