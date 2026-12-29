import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/platform/platform_info.dart';
import 'notification_sound.dart';

/// The `ringtonePath` for the incoming-call screen: the ringtone picked in
/// Settings > Notifications > Sounds, else the phone's own. Works in the
/// background push isolate too (it reads SharedPreferences itself).
Future<String> callRingtonePath() async {
  const system = 'system_ringtone_default';
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final s = AppSound.byId(prefs.getString(kCallSoundPref));
    if (s == null || !s.isRingtone) return system;
    return PlatformInfo.isIOS ? s.iosFile : s.rawName;
  } catch (_) {
    return system;
  }
}
