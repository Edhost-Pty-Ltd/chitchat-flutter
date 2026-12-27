import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';

import '../../../core/platform/platform_info.dart';

/// The phone's own call screen (CallKit on iOS, ConnectionService on Android)
/// through flutter_callkit_incoming. Browsers have none: every call here does
/// nothing on the web, where the app rings in-app instead
/// (widgets/web_incoming_call.dart).
/// How a call's other person is recorded in the iPhone's Phone app (Recents).
///
/// flutter_callkit_incoming normally replaces the handle with an "encrypted"
/// blob of the caller's name, number, call id and room, made with a key that
/// is published in the plugin's source. iOS shows that blob as a "Social
/// profile" in Recents. ChitChat never reads it back, so the plain value goes
/// to iOS instead (`normalHandle: 1`), marked as a phone number when it is
/// one, which lets iOS show the matching contact's name and photo.
abstract final class CallKitHandle {
  static final _e164 = RegExp(r'^\+[1-9]\d{6,14}$');

  /// `number` for an E.164 phone number, else `generic` (a name).
  static String typeOf(String handle) => _e164.hasMatch(handle.replaceAll(' ', '')) ? 'number' : 'generic';

  /// The value iOS stores: the number without spaces, or the name as is.
  static String valueOf(String handle) => typeOf(handle) == 'number' ? handle.replaceAll(' ', '') : handle;
}

abstract final class NativeCallUi {
  static Future<void> showIncoming(CallKitParams params) async {
    if (!PlatformInfo.ringsInApp) await FlutterCallkitIncoming.showCallkitIncoming(params);
  }

  /// An outgoing call in the phone's call system. iOS only: then a phone
  /// call coming in offers "Hold & Accept" instead of cutting this call off.
  static Future<void> startOutgoing(CallKitParams params) async {
    if (PlatformInfo.isIOS) await FlutterCallkitIncoming.startCall(params);
  }
  static Future<void> endCall(String id) async {
    if (!PlatformInfo.ringsInApp) await FlutterCallkitIncoming.endCall(id);
  }

  /// Hold or resume a call in the phone's call UI (CallKit).
  static Future<void> holdCall(String id, {required bool onHold}) async {
    if (!PlatformInfo.ringsInApp) await FlutterCallkitIncoming.holdCall(id, isOnHold: onHold);
  }
  static Future<void> setCallConnected(String id) async {
    if (!PlatformInfo.ringsInApp) await FlutterCallkitIncoming.setCallConnected(id);
  }

  static Future<List<CallKitParams>> activeCalls() async =>
      PlatformInfo.ringsInApp ? const [] : await FlutterCallkitIncoming.activeCalls();

  /// CallKit events, shared. The plugin's event channel has ONE receiver:
  /// every new listen() on FlutterCallkitIncoming.onEvent replaces the last
  /// one (natively and in Dart). A second listener (the VoIP token saver)
  /// therefore silently took Answer/Decline away from the call controller,
  /// and answering did nothing. So the channel is listened to exactly once
  /// here and fanned out to any number of Dart listeners.
  static final Stream<CallEvent?> events =
      PlatformInfo.ringsInApp ? const Stream<CallEvent?>.empty() : FlutterCallkitIncoming.onEvent.asBroadcastStream();

  static Future<void> requestFullIntentPermission() async {
    if (!PlatformInfo.ringsInApp) await FlutterCallkitIncoming.requestFullIntentPermission();
  }

  static Future<String?> voipToken() async {
    if (PlatformInfo.ringsInApp) return null;
    final t = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
    return t is String ? t : null;
  }
}
