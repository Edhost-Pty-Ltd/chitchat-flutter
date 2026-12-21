import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';

import '../../../core/platform/platform_info.dart';

/// The phone's own call screen (CallKit on iOS, ConnectionService on Android)
/// through flutter_callkit_incoming. Browsers have none: every call here does
/// nothing on the web, where the app rings in-app instead
/// (widgets/web_incoming_call.dart).
abstract final class NativeCallUi {
  static Future<void> showIncoming(CallKitParams params) async {
    if (!kIsWeb) await FlutterCallkitIncoming.showCallkitIncoming(params);
  }

  /// An outgoing call in the phone's call system. iOS only: then a phone
  /// call coming in offers "Hold & Accept" instead of cutting this call off.
  static Future<void> startOutgoing(CallKitParams params) async {
    if (!kIsWeb && PlatformInfo.isIOS) await FlutterCallkitIncoming.startCall(params);
  }
  static Future<void> endCall(String id) async {
    if (!kIsWeb) await FlutterCallkitIncoming.endCall(id);
  }

  /// Hold or resume a call in the phone's call UI (CallKit).
  static Future<void> holdCall(String id, {required bool onHold}) async {
    if (!kIsWeb) await FlutterCallkitIncoming.holdCall(id, isOnHold: onHold);
  }
  static Future<void> setCallConnected(String id) async {
    if (!kIsWeb) await FlutterCallkitIncoming.setCallConnected(id);
  }

  static Future<List<CallKitParams>> activeCalls() async =>
      kIsWeb ? const [] : await FlutterCallkitIncoming.activeCalls();

  /// CallKit events, shared. The plugin's event channel has ONE receiver:
  /// every new listen() on FlutterCallkitIncoming.onEvent replaces the last
  /// one (natively and in Dart). A second listener (the VoIP token saver)
  /// therefore silently took Answer/Decline away from the call controller,
  /// and answering did nothing. So the channel is listened to exactly once
  /// here and fanned out to any number of Dart listeners.
  static final Stream<CallEvent?> events =
      kIsWeb ? const Stream<CallEvent?>.empty() : FlutterCallkitIncoming.onEvent.asBroadcastStream();

  static Future<void> requestFullIntentPermission() async {
    if (!kIsWeb) await FlutterCallkitIncoming.requestFullIntentPermission();
  }

  static Future<String?> voipToken() async {
    if (kIsWeb) return null;
    final t = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
    return t is String ? t : null;
  }
}
