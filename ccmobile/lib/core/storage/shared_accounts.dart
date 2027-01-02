import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Numbers signed in on this phone, shared between ChitChat and ChitChat
/// Business, so each app offers `Continue with <number>` for numbers used in
/// the other one. iOS: their App Group; Android: a provider only the other
/// ChitChat app (same signing key) can read. Only phone numbers, no tokens.
class SharedAccounts {
  SharedAccounts._();
  static const _channel = MethodChannel('chitchat/shared_accounts');

  static bool get _supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android);

  /// This app's numbers, for the other app to read.
  static Future<void> publish(List<String> numbers) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('publish', {'numbers': numbers});
    } catch (e) {
      debugPrint('[shared-accounts] publish failed: $e');
    }
  }

  /// Numbers the other ChitChat app has signed in with on this phone.
  static Future<List<String>> fromOtherApp() async {
    if (!_supported) return const [];
    try {
      return await _channel.invokeListMethod<String>('read') ?? const [];
    } catch (e) {
      debugPrint('[shared-accounts] read failed: $e');
      return const [];
    }
  }
}
