import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../app/brand_config.dart';
import '../../../core/device/device_identity.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/local_prefs.dart';
import '../../auth/providers/auth_flow.dart';
import '../../calls/providers/call_controller.dart';
import '../../calls/services/caller_label.dart';
import '../widgets/in_app_banner.dart';
import 'in_app_notice.dart';
import '../../personalisation/domain/call_ringtone.dart';
import 'message_notifications.dart';
import '../../../core/platform/platform_info.dart';
import '../../calls/services/native_call_ui.dart';
import '../../../core/errors/crash_report.dart';
import '../../chats/data/trip_notifications.dart';

const _channels = [
  AndroidNotificationChannel(
    'messages',
    'Messages',
    description: 'New messages and reactions',
    importance: Importance.high,
  ),
  AndroidNotificationChannel(
    'status',
    'Status updates',
    description: 'Reactions to your status',
    importance: Importance.defaultImportance,
  ),
  AndroidNotificationChannel(
    'calls',
    'Calls',
    description: 'Missed calls',
    importance: Importance.high,
  ),
  AndroidNotificationChannel(
    'reminders',
    'Reminders',
    description: 'Meeting and personal reminders',
    importance: Importance.high,
  ),
];

/// Runs in a background isolate when a data push arrives with the app closed.
/// Only call pushes need work here: show the full-screen ringer.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  final data = message.data;
  // Android message pushes are data-only so the app can draw them with the
  // sender's photo and a Reply box. iOS shows its own alert. The banner does
  // not wait for Firebase: only a photo that is not cached yet needs it.
    // A live trip shared with me: the ongoing lock-screen notification.
  if (data['type'] == 'trip' && PlatformInfo.isAndroid) {
    final local = FlutterLocalNotificationsPlugin();
    await local.initialize(
      settings: notificationInitSettings(),
      onDidReceiveBackgroundNotificationResponse: notificationBackgroundResponse,
    );
    await TripNotifications.show(local, data);
    return;
  }
  if (data['type'] == 'message' && PlatformInfo.isAndroid) {
    final local = FlutterLocalNotificationsPlugin();
    await local.initialize(
      settings: notificationInitSettings(),
      onDidReceiveBackgroundNotificationResponse:
          notificationBackgroundResponse,
    );
    await showMessageNotification(local, data);
    // The second tick: this phone has the message. Written by this device
    // (the rules accept it only from the recipient), never assumed from the
    // push being accepted by FCM.
    await acknowledgeDelivery(data);
    return;
  }
  // Call push: initialize Firebase if not already done (background isolate).
  // Guard against double-init when the app is running (foreground handler
  // also funnels cancelled calls through handleCallPush).
  if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  await handleCallPush(data);
}

/// Tell the server this phone received the incoming call (functions ackCall).
/// Works from the background isolate too (no providers there).
Future<void> acknowledgeCall(String callId) async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    if (FirebaseAuth.instance.currentUser == null) return;
    await FirebaseFunctions.instanceFor(region: 'africa-south1')
        .httpsCallable('ackCall')
        .call<void>({'callId': callId})
        .timeout(const Duration(seconds: 10));
  } catch (_) {
    // The open app acknowledges it again from the calls listener.
  }
}

/// "Delivered" for a message push that reached this phone while the app was
/// in the background or closed (Android; iPhones report it when the app
/// next runs, see DeliveryReceipts).
Future<void> acknowledgeDelivery(Map<String, dynamic> data) async {
  final chatId = data['chatId'] as String?;
  final messageId = data['messageId'] as String?;
  if (chatId == null || messageId == null) return;
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid == data['senderId']) return;
    await FirebaseFirestore.instanceFor(
          app: Firebase.app(),
          databaseId: kFirestoreDatabaseId,
        )
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId)
        .update({'deliveredTo.$uid': FieldValue.serverTimestamp()})
        .timeout(const Duration(seconds: 8));
  } catch (_) {
    // Already marked, offline, or signed out: the app marks it when it runs.
  }
}

/// Call push payload (functions/src/calls/calls.service.ts startCall).
Future<void> handleCallPush(Map<String, dynamic> data) async {
  final type = data['type'];
  if (type == 'call_cancelled') {
    final id = data['callId'] as String?;
    if (id != null) await NativeCallUi.endCall(id);
    return;
  }
  if (type != 'call') return;
  final callId = data['callId'] as String;
  // This phone has the call: the caller's screen turns to "Ringing...".
  unawaited(acknowledgeCall(callId));
  // The function payload includes callerPhotoPath (a Firebase Storage path)
  // when the caller has a photo set. The MediaService resolves it to a URL
  // that the Android call screen can display.
  // Ring first: waking the screen must not wait on the network. The photo is
  // best effort and skipped when it takes more than a moment.
  final photoPath = data['callerPhotoPath'] as String?;
  String? avatarUrl;
  if (photoPath != null && photoPath.isNotEmpty) {
    try {
      avatarUrl = await FirebaseStorage.instance
          .ref(photoPath)
          .getDownloadURL()
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
  final phone = data['callerPhone'] as String?;
  final label = await callerLabel(
    phone: phone,
    uid: data['callerId'] as String?,
    fallback: data['callerName'] as String? ?? 'Incoming call',
  );
  final ringtone = await callRingtonePath();
  await NativeCallUi.showIncoming(
    CallKitParams(
      id: callId,
      nameCaller: label,
      handle: CallKitHandle.valueOf(phone?.isNotEmpty == true ? phone! : label),
      type: data['callType'] == 'video' ? 1 : 0,
      duration: 60000,
      avatar: avatarUrl,
      extra: {'callId': callId, 'room': data['room']},
      android: AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        // ic_notification.png ships per flavor at every density and is used
        // by the plugin as the monochrome status-bar small icon.
        ringtonePath: ringtone,
        backgroundColor: '#0A2463',
        actionColor: '#3E92CC',
        textColor: '#ffffff',
        incomingCallNotificationChannelName: 'Incoming calls',
        missedCallNotificationChannelName: 'Missed calls',
        isShowFullLockedScreen: true,
        textAccept: 'Answer',
        textDecline: 'Decline',
      ),
      ios: IOSParams(
        // The plain number or name in the Phone app's Recents (see CallKitHandle).
        handleType: CallKitHandle.typeOf(
          phone?.isNotEmpty == true ? phone! : label,
        ),
        normalHandle: 1,
        supportsVideo: true,
        // Call waiting: "Hold & Accept" while on another call.
        maximumCallGroups: 2,
        maximumCallsPerCallGroup: 1,
        // The ringtone picked in Settings > Sounds, else the phone's default.
        ringtonePath: ringtone,
        supportsDTMF: false,
        supportsHolding: true,
        supportsGrouping: false,
        supportsUngrouping: false,
      ),
    ),
  );
}

class PushService {
  PushService(this.ref);
  final Ref ref;
  final _local = FlutterLocalNotificationsPlugin();
  StreamSubscription<String>? _tokenSub;
  StreamSubscription<CallEvent?>? _voipSub;
  bool _initialised = false;

  /// Chat the user is looking at (no banner for it).
  String? activeChatId;

  Future<void> init() async {
    if (_initialised) return;
    _initialised = true;
    // The web gets no pushes (the functions only target android/ios device
    // rows): chats, calls and statuses update live through Firestore while
    // the tab is open, and calls ring in-app (IncomingCallWatcher).
    if (PlatformInfo.ringsInApp) return;
    // FIRST, before anything that can wait or fail: without this listener
    // Answer on the CallKit banner / lock screen reaches nothing in Dart
    // (iOS shows the call as connected, the caller keeps ringing).
    ref.read(callControllerProvider.notifier).attachCallKitEvents();
    FirebaseMessaging.onMessage.listen(_onForeground);
    if (PlatformInfo.isIOS) {
      _foregroundPush.setMethodCallHandler((call) async {
        if (call.method == 'message' && call.arguments is Map) {
          _showInApp(Map<String, dynamic>.from(call.arguments as Map));
        }
      });
    }
    FirebaseMessaging.onMessageOpenedApp.listen((m) => _openData(m.data));
    // A push tap that launched the app. Not awaited: on iOS this waits for the
    // plugin to gather the launch notification and must not hold up start-up.
    unawaited(
      FirebaseMessaging.instance
          .getInitialMessage()
          .then((initial) {
            if (initial != null) {
              Future.delayed(
                const Duration(milliseconds: 800),
                () => _openData(initial.data),
              );
            }
          })
          .catchError(
            (Object e) => debugPrint('[push] getInitialMessage failed: $e'),
          ),
    );
    await _step('local notifications', () async {
      await _local.initialize(
        settings: notificationInitSettings(),
        onDidReceiveNotificationResponse: _onNotificationResponse,
        onDidReceiveBackgroundNotificationResponse:
            notificationBackgroundResponse,
      );
      final android = _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      for (final c in _channels) {
        await android?.createNotificationChannel(c);
      }
      // A tap on one of our own notifications that started the app.
      final launch = await _local.getNotificationAppLaunchDetails();
      final launchResponse = launch?.notificationResponse;
      if ((launch?.didNotificationLaunchApp ?? false) &&
          launchResponse != null) {
        Future.delayed(
          const Duration(milliseconds: 800),
          () => _onNotificationResponse(launchResponse),
        );
      }
    });
  }

  /// Ask for permission and register this device's tokens for [uid].
  /// Each step is independent: one failing (for example FCM registration on
  /// iOS before APNs is ready) must not stop the others, and failures are
  /// reported to Crashlytics instead of being dropped.
  Future<void> registerDevice(String uid) async {
    if (PlatformInfo.ringsInApp) return;
    final messaging = ref.read(messagingProvider);
    // The row itself, so the server knows this device even before a token.
    await _step('device row', () => _save(uid));
    NotificationSettings? settings;
    await _step('permission', () async {
      settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
    });
    if (PlatformInfo.isAndroid) {
      await _step('android permissions', () async {
        await _local
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission();
        await NativeCallUi.requestFullIntentPermission();
        // Ask now so answering from the lock screen is not blocked by a dialog.
        await Permission.microphone.request();
      });
    }
    if (PlatformInfo.isIOS) {
      // PushKit can deliver the VoIP token after start-up; save it whenever.
      _voipSub ??= NativeCallUi.events.listen((e) async {
        if (e is CallEventActionDidUpdateDevicePushTokenVoip) {
          await _saveVoip(uid);
        }
      });
      await _step('voip token', () => _saveVoip(uid));
      // Message notifications go straight to APNs with this token
      // (functions sendIosAlert); iOS issues it at launch (AppDelegate).
      _apns.setMethodCallHandler((call) async {
        if (call.method == 'changed' && call.arguments is String) {
          await _step(
            'save apns',
            () => _save(uid, apns: call.arguments as String),
          );
        }
      });
      await _step('apns token', () async {
        final t = await _apns.invokeMethod<String>('token');
        if (t != null && t.isNotEmpty) await _save(uid, apns: t);
      });
    }
    if (settings?.authorizationStatus == AuthorizationStatus.denied) return;
    // iOS gets message notifications straight from APNs (apnsToken above);
    // Firebase's installation-id registration fails there
    // ([firebase_messaging/invalid-request]) and is not needed.
    if (PlatformInfo.isIOS) return;
    // FCM direct-send target is the Firebase Installation ID, delivered on
    // onRegistered after register(). Subscribe first so the event is not missed.
    await _tokenSub?.cancel();
    _tokenSub = messaging.onRegistered.listen(
      (fid) => _step('save fid', () => _save(uid, fid: fid)),
    );
    await _step(
      'fcm register',
      () => messaging.register().timeout(const Duration(seconds: 30)),
    );
  }

  Future<void> _saveVoip(String uid) async {
    final voip = await NativeCallUi.voipToken();
    if (voip is String && voip.isNotEmpty) await _save(uid, voip: voip);
  }

  Future<void> _step(String what, Future<void> Function() run) async {
    try {
      await run();
    } catch (e, st) {
      debugPrint('[push] $what failed: $e');
      try {
        await reportError(e, st, reason: 'push registration: $what');
      } catch (_) {}
    }
  }

  /// Same id as the linked-devices row, so removing a device drops its pushes.
  Future<String> _deviceId() => stableDeviceId(ref.read(sharedPrefsProvider));

  static const _apns = MethodChannel('chitchat/apns');

  Future<void> _save(
    String uid, {
    String? fid,
    String? voip,
    String? apns,
  }) async {
    final info = await PackageInfo.fromPlatform();
    String? model;
    try {
      model = PlatformInfo.isAndroid
          ? (await DeviceInfoPlugin().androidInfo).model
          : (await DeviceInfoPlugin().iosInfo).utsname.machine;
    } catch (_) {}

    // Get phone number for single-login enforcement
    final phoneNumber = FirebaseAuth.instance.currentUser?.phoneNumber;

    await ref
        .read(firestoreProvider)
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(await _deviceId())
        .set({
          'platform': PlatformInfo.isIOS ? 'ios' : 'android',
          'app': ref.read(brandProvider).appKey,
          'phoneNumber': phoneNumber,
          'fid': ?fid,
          'voipToken': ?voip,
          'apnsToken': ?apns,
          'appVersion': '${info.version}+${info.buildNumber}',
          'model': ?model,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  /// Sign-out: stop pushes to this device for the old account.
  Future<void> unregister(String uid) async {
    if (PlatformInfo.ringsInApp) return;
    await _tokenSub?.cancel();
    _tokenSub = null;
    await _voipSub?.cancel();
    _voipSub = null;
    try {
      await ref
          .read(firestoreProvider)
          .collection('users')
          .doc(uid)
          .collection('devices')
          .doc(await _deviceId())
          .delete();
      await ref.read(messagingProvider).unregister();
    } catch (_) {}
  }

  Future<void> _onForeground(RemoteMessage m) async {
    final data = m.data;
        if (data['type'] == 'call' || data['type'] == 'call_cancelled') {
      await handleCallPush(data);
      return;
    }
    // The app may be open behind the lock screen: keep the trip up to date.
    if (data['type'] == 'trip') {
      await TripNotifications.show(FlutterLocalNotificationsPlugin(), data);
      return;
    }
    // OTP code delivered via push: auto-fill into the OTP screen if it's open.
    if (data['type'] == 'otp') {
      final code = data['code'] as String?;
      if (code != null && code.length == 6) {
        ref.read(pendingOtpCodeProvider.notifier).set(code);
      }
      return; // no banner needed
    }
    _showInApp(data, title: m.notification?.title, body: m.notification?.body);
  }

  /// A push while the app is open: no system notification. Messages and
  /// reactions are already on screen as the in-app banner, shown from the
  /// live chat list the moment they arrive (InAppBannerWatcher); the push
  /// comes later and is dropped. Other pushes get the banner here. iOS
  /// pushes come from AppDelegate (chitchat/foreground_push), which keeps
  /// them out of the system banner; Android's from onMessage.
  void _showInApp(Map<String, dynamic> data, {String? title, String? body}) {
    final type = data['type'];
    if (type == 'message' || type == 'reaction') return;
    final notice = InAppNotice.fromData(data, title: title, body: body);
    if (notice != null) {
      unawaited(InAppBanner.show(notice, ref.read(goRouterProvider)));
    }
  }

  static const _foregroundPush = MethodChannel('chitchat/foreground_push');

  Future<void> _onNotificationResponse(NotificationResponse r) async {
    if (r.actionId == kReplyAction) {
      try {
        await sendNotificationReply(r.payload, r.input);
      } catch (e) {
        debugPrint('[push] notification reply failed: $e');
      }
      return;
    }
    _openPayload(r.payload);
  }

  void _openPayload(String? payload) {
    if (payload == null) return;
    if (payload.startsWith('{')) {
      try {
        _openData(Map<String, dynamic>.from(jsonDecode(payload) as Map));
      } catch (_) {}
      return;
    }
    final parts = payload.split('|');
    _openData({
      'type': parts[0],
      'chatId': parts.length > 1 ? parts[1] : '',
      'statusId': parts.length > 2 ? parts[2] : '',
    });
  }

  void _openData(Map<String, dynamic> data) {
    final router = ref.read(goRouterProvider);
    final chatId = data['chatId'] as String?;
    // OTP code tapped from background/terminated: set it so the OTP screen auto-fills.
    if (data['type'] == 'otp') {
      final code = data['code'] as String?;
      if (code != null && code.length == 6) {
        ref.read(pendingOtpCodeProvider.notifier).set(code);
      }
      return;
    }
        switch (data['type']) {
      case 'trip':
        if (chatId != null && chatId.isNotEmpty) router.push(Routes.chat(chatId));
      case 'message':
      case 'reaction':
        if (chatId != null && chatId.isNotEmpty) {
          router.push(Routes.chat(chatId));
        }
      case 'status_reaction':
      case 'status_reshare':
        router.go(Routes.myStatuses);
      // "Get notifications": their new status.
      case 'status_posted':
        final owner = data['ownerId'] as String?;
        if (owner != null && owner.isNotEmpty) {
          router.push(
            Routes.statusViewer(
              owner,
              startStatusId: data['statusId'] as String?,
            ),
          );
        }
      default:
        break;
    }
  }
}

final pushServiceProvider = Provider<PushService>((ref) => PushService(ref));
