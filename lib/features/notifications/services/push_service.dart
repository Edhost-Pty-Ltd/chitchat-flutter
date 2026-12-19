import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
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
import '../../calls/providers/call_controller.dart';
import '../../calls/services/caller_label.dart';
import 'message_notifications.dart';
import '../../../core/platform/platform_info.dart';
import '../../calls/services/native_call_ui.dart';
import '../../../core/errors/crash_report.dart';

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
  if (data['type'] == 'message' && PlatformInfo.isAndroid) {
    final local = FlutterLocalNotificationsPlugin();
    await local.initialize(
      settings: notificationInitSettings(),
      onDidReceiveBackgroundNotificationResponse: notificationBackgroundResponse,
    );
    await showMessageNotification(local, data);
    return;
  }
  await Firebase.initializeApp();
  await handleCallPush(data);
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
  await NativeCallUi.showIncoming(
    CallKitParams(
      id: callId,
      nameCaller: label,
      handle: phone?.isNotEmpty == true ? phone : label,
      type: data['callType'] == 'video' ? 1 : 0,
      duration: 60000,
      avatar: avatarUrl,
      extra: {'callId': callId, 'room': data['room']},
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        // ic_notification.png ships per flavor at every density and is used
        // by the plugin as the monochrome status-bar small icon.
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#0A2463',
        actionColor: '#3E92CC',
        textColor: '#ffffff',
        incomingCallNotificationChannelName: 'Incoming calls',
        missedCallNotificationChannelName: 'Missed calls',
        isShowFullLockedScreen: true,
        textAccept: 'Answer',
        textDecline: 'Decline',
      ),
      ios: const IOSParams(
        handleType: 'generic',
        supportsVideo: true,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
        // No Ringtone.caf is bundled; use the phone's default ringtone.
        ringtonePath: 'system_ringtone_default',
        supportsDTMF: false,
        supportsHolding: false,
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
    if (kIsWeb) return;
    // FIRST, before anything that can wait or fail: without this listener
    // Answer on the CallKit banner / lock screen reaches nothing in Dart
    // (iOS shows the call as connected, the caller keeps ringing).
    ref.read(callControllerProvider.notifier).attachCallKitEvents();
    FirebaseMessaging.onMessage.listen(_onForeground);
    FirebaseMessaging.onMessageOpenedApp.listen((m) => _openData(m.data));
    // A push tap that launched the app. Not awaited: on iOS this waits for the
    // plugin to gather the launch notification and must not hold up start-up.
    unawaited(FirebaseMessaging.instance.getInitialMessage().then((initial) {
      if (initial != null) {
        Future.delayed(const Duration(milliseconds: 800), () => _openData(initial.data));
      }
    }).catchError((Object e) => debugPrint('[push] getInitialMessage failed: $e')));
    await _step('local notifications', () async {
      await _local.initialize(
        settings: notificationInitSettings(),
        onDidReceiveNotificationResponse: _onNotificationResponse,
        onDidReceiveBackgroundNotificationResponse: notificationBackgroundResponse,
      );
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      for (final c in _channels) {
        await android?.createNotificationChannel(c);
      }
      // A tap on one of our own notifications that started the app.
      final launch = await _local.getNotificationAppLaunchDetails();
      final launchResponse = launch?.notificationResponse;
      if ((launch?.didNotificationLaunchApp ?? false) && launchResponse != null) {
        Future.delayed(const Duration(milliseconds: 800), () => _onNotificationResponse(launchResponse));
      }
    });
  }


  /// Ask for permission and register this device's tokens for [uid].
  /// Each step is independent: one failing (for example FCM registration on
  /// iOS before APNs is ready) must not stop the others, and failures are
  /// reported to Crashlytics instead of being dropped.
  Future<void> registerDevice(String uid) async {
    if (kIsWeb) return;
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
          await _step('save apns', () => _save(uid, apns: call.arguments as String));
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
        await reportError(
          e,
          st,
          reason: 'push registration: $what',
        );
      } catch (_) {}
    }
  }

  /// Same id as the linked-devices row, so removing a device drops its pushes.
  Future<String> _deviceId() => stableDeviceId(ref.read(sharedPrefsProvider));

  static const _apns = MethodChannel('chitchat/apns');

  Future<void> _save(String uid, {String? fid, String? voip, String? apns}) async {
    final info = await PackageInfo.fromPlatform();
    String? model;
    try {
      model = PlatformInfo.isAndroid
          ? (await DeviceInfoPlugin().androidInfo).model
          : (await DeviceInfoPlugin().iosInfo).utsname.machine;
    } catch (_) {}
    await ref
        .read(firestoreProvider)
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(await _deviceId())
        .set({
          'platform': PlatformInfo.isIOS ? 'ios' : 'android',
          'app': ref.read(brandProvider).appKey,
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
    if (kIsWeb) return;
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
    if (data['chatId'] != null && data['chatId'] == activeChatId) return;
    // iOS shows these itself while the app is open (AppDelegate willPresent),
    // with the sender's photo; drawing one here too would show it twice.
    if (PlatformInfo.isIOS) return;
    if (data['type'] == 'message') {
      await showMessageNotification(
        _local,
        data,
        color: ref.read(brandProvider).primary.toARGB32(),
      );
      return;
    }
    final n = m.notification;
    if (n == null) return;
    await _local.show(
      id: (data['chatId'] ?? m.messageId ?? '').hashCode,
      title: n.title,
      body: n.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          data['type'] == 'status_reaction' ? 'status' : 'messages',
          data['type'] == 'status_reaction' ? 'Status updates' : 'Messages',
          importance: Importance.high,
          priority: Priority.high,
          color: ref.read(brandProvider).primary,
          groupKey: data['chatId'] as String?,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBadge: true,
        ),
      ),
      payload: _encode(data),
    );
  }

  static String _encode(Map<String, dynamic> data) => [
    data['type'] ?? '',
    data['chatId'] ?? '',
    data['statusId'] ?? '',
  ].join('|');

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
    switch (data['type']) {
      case 'message':
      case 'reaction':
        if (chatId != null && chatId.isNotEmpty) {
          router.push(Routes.chat(chatId));
        }
      case 'status_reaction':
        router.go(Routes.myStatuses);
      default:
        break;
    }
  }
}

final pushServiceProvider = Provider<PushService>((ref) => PushService(ref));
