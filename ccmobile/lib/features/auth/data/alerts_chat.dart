import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';

/// The ChitChat Alerts account (functions/src/auth/alerts_bot.ts):
/// an official contact that delivers OTP codes and security notifications.
const kAlertsUid = 'chitchat_alerts';

bool isAlertsAccount(String? uid) => uid == kAlertsUid;

/// Same id the functions give a direct chat (directChatId).
String alertsChatId(String uid) => 'd_${([uid, kAlertsUid]..sort()).join('_')}';

/// Whether [uid] belongs to any official system account (calendar or alerts).
bool isOfficialAccount(String? uid) => uid == kAlertsUid || uid == 'chitchat_calendar';

/// Opened once per sign-in: ensures the Alerts chat exists and says hello
/// the first time.
class AlertsChat {
  AlertsChat(this._ref);
  final Ref _ref;
  String? _openedFor;
  ProviderSubscription<String?>? _sub;

  void start() {
    _sub ??= _ref.listen<String?>(
      currentUidProvider,
      (_, uid) => _open(uid),
      fireImmediately: true,
    );
  }

  Future<void> _open(String? uid) async {
    if (uid == null || _openedFor == uid) return;
    _openedFor = uid;
    try {
      await _ref.read(functionsApiProvider).openAlertsChat();
    } catch (e) {
      debugPrint('[alerts] openAlertsChat failed: $e');
      _openedFor = null;
    }
  }

  void dispose() => _sub?.close();
}

final alertsChatProvider = Provider<AlertsChat>((ref) {
  final c = AlertsChat(ref);
  ref.onDispose(c.dispose);
  return c;
});
