import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/firebase/firebase_providers.dart'
    show kFirestoreDatabaseId;
import '../../../core/utils/content_filter.dart';
import '../../calls/services/caller_label.dart';
import '../../personalisation/domain/notification_sound.dart';

/// Inline "Reply" on message notifications. The iOS category of the same name
/// is also registered natively (AppDelegate.swift), which sends replies typed
/// on pushes that iOS showed itself.
const kMessageCategory = 'MESSAGE';
const kReplyAction = 'reply';


/// Settings shared by the main isolate and the background isolates.
InitializationSettings notificationInitSettings() => InitializationSettings(
  android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
  iOS: DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
    notificationCategories: [
      DarwinNotificationCategory(
        kMessageCategory,
        actions: [
          DarwinNotificationAction.text(
            kReplyAction,
            'Reply',
            buttonTitle: 'Send',
            placeholder: 'Message',
          ),
        ],
      ),
    ],
  ),
);

/// Draw a message notification from a push's data (Android in every state,
/// iOS while the app is open). The sender is shown by the name saved in my
/// contacts, otherwise by their number. Group messages read: sender, group
/// name, message.
Future<void> showMessageNotification(
  FlutterLocalNotificationsPlugin local,
  Map<String, dynamic> data, {
  int? color,
}) async {
  final chatId = data['chatId'] as String? ?? '';
  final isGroup = data['isGroup'] == 'true';
  final senderLabel = await callerLabel(
    phone: data['senderPhone'] as String?,
    uid: data['senderId'] as String?,
    fallback: data['senderName'] as String? ?? 'New message',
  );
  // The server sends a group's name as the title.
  final groupName = isGroup ? (data['title'] as String? ?? 'Group') : null;
  var body = data['body'] as String? ?? 'New message';
  // The server prefixes group messages with its own name for the sender. The
  // sender has a line of their own here, so the message is just the text.
  final serverName = data['senderName'] as String?;
  if (isGroup && serverName != null && body.startsWith('$serverName: ')) {
    body = body.substring(serverName.length + 2);
  }

  final photoPath = data['senderPhotoPath'] as String?;
  final messageId = data['messageId'] as String?;
  final id = chatId.hashCode;
  final when = DateTime.now();
  final payload = jsonEncode({'type': 'message', 'chatId': chatId});
  // The recipient's chosen sound, sent by the server (a bundled sound only).
  final sound = AppSound.byId(data['sound'] as String?);
  final custom = sound != null && !sound.isRingtone ? sound : null;
  final channelId = AppSound.messageChannelId(custom?.id);
  if (custom != null && Platform.isAndroid) {
    // One channel per sound: Android fixes a channel's sound at creation.
    await local
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(
          AndroidNotificationChannel(
            channelId,
            'Messages (${custom.name})',
            description: 'New messages and reactions',
            importance: Importance.high,
            sound: RawResourceAndroidNotificationSound(custom.rawName),
          ),
        );
  }
  Future<void> post(Uint8List? photo, {bool silent = false}) {
    final person = Person(
      name: senderLabel,
      key: data['senderId'] as String?,
      icon: photo == null ? null : ByteArrayAndroidIcon(photo),
    );
    return local.show(
      id: id,
      title: senderLabel,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          custom == null ? 'Messages' : 'Messages (${custom.name})',
          channelDescription: 'New messages and reactions',
          importance: Importance.high,
          priority: Priority.high,
          sound: custom == null ? null : RawResourceAndroidNotificationSound(custom.rawName),
          category: AndroidNotificationCategory.message,
          color: color == null ? null : Color(color),
          largeIcon: photo == null ? null : ByteArrayAndroidBitmap(photo),
          // The photo update must not ring or pop up a second time.
          onlyAlertOnce: silent,
          // Groups: the sender is the title and the message the text. Android
          // has no line between those two, so the group name goes in the top
          // line, after the app name. (Android's conversation style would put
          // the group first.)
          subText: groupName,
          styleInformation: groupName != null
              ? BigTextStyleInformation(body)
              : MessagingStyleInformation(
                  person,
                  groupConversation: false,
                  messages: [Message(body, when, person)],
                ),
          actions: [
            AndroidNotificationAction(
              kReplyAction,
              'Reply',
              inputs: [const AndroidNotificationActionInput(label: 'Message')],
              showsUserInterface: false,
              allowGeneratedReplies: true,
            ),
          ],
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentList: true,
          presentSound: true,
          sound: custom?.iosFile,
          presentBadge: true,
          subtitle: groupName,
          threadIdentifier: chatId,
          categoryIdentifier: kMessageCategory,
        ),
      ),
      payload: payload,
    );
  }

  // Show it at once. The sender's photo comes from the device cache; if it
  // is not there yet, it is downloaded and added to the notification after.
  final cached = await _cachedAvatar(photoPath);
  // If no photo, generate a placeholder avatar (blue circle + initial).
  final avatar =
      cached ??
      (photoPath == null || photoPath.isEmpty
          ? await _placeholderAvatar(senderLabel)
          : null);
  _latestShown[chatId] = messageId;
  await post(avatar);
  if (cached != null || photoPath == null || photoPath.isEmpty) return;
  final fresh = await _downloadAvatar(photoPath);
  // Skip if a newer message replaced it, or the user opened or dismissed it.
  if (fresh == null || _latestShown[chatId] != messageId) return;
  try {
    final active = await local.getActiveNotifications();
    if (!active.any((n) => n.id == id)) return;
  } catch (_) {
    return;
  }
  await post(fresh, silent: true);
}

/// Latest message drawn per chat in this isolate, so a photo that arrives
/// late never puts an older message back on screen.
final _latestShown = <String, String?>{};

/// Sender photos kept on the device. Upload paths are unique, so a changed
/// photo gets a new file.
Future<File?> _avatarFile(String path) async {
  try {
    final dir = await getTemporaryDirectory();
    final name = path.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return File('${dir.path}/notification_avatars/$name');
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> _cachedAvatar(String? path) async {
  if (path == null || path.isEmpty) return null;
  try {
    final file = await _avatarFile(path);
    if (file != null && await file.exists()) return await file.readAsBytes();
  } catch (_) {}
  return null;
}

Future<Uint8List?> _downloadAvatar(String path) async {
  try {
    // The background push isolate starts Firebase only when a photo is needed.
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    final bytes = await FirebaseStorage.instance
        .ref(path)
        .getData(2 * 1024 * 1024)
        .timeout(const Duration(seconds: 3));
    if (bytes == null) return null;
    final file = await _avatarFile(path);
    if (file != null) {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    }
    return bytes;
  } catch (_) {
    return null;
  }
}

/// Generate a 192×192 placeholder avatar — blue circle with the first
/// initial in white — matching the iOS Contacts / Messages default style.
/// Used when the sender has no profile photo so Android shows a person avatar
/// instead of falling back to the app launcher icon.
Future<Uint8List?> _placeholderAvatar(String name) async {
  try {
    const size = 192.0;
    const radius = size / 2;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, size, size));

    // Blue circle background (ChitChat blue)
    final bgPaint = ui.Paint()..color = const ui.Color(0xFF1A82C4);
    canvas.drawCircle(const ui.Offset(radius, radius), radius, bgPaint);

    // First letter of the name in white
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final paragraphBuilder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: ui.TextAlign.center,
              fontSize: size * 0.44,
              fontWeight: ui.FontWeight.bold,
            ),
          )
          ..pushStyle(ui.TextStyle(color: const ui.Color(0xFFFFFFFF)))
          ..addText(initial);
    final paragraph = paragraphBuilder.build()
      ..layout(ui.ParagraphConstraints(width: size));
    final textY = (size - paragraph.height) / 2;
    canvas.drawParagraph(paragraph, ui.Offset(0, textY));

    final picture = recorder.endRecording();
    final image = await picture.toImage(size.toInt(), size.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Send a reply typed into a notification. Works without the app's UI: the
/// signed-in user is restored by Firebase Auth from the device.
Future<bool> sendNotificationReply(String? payload, String? input) async {
  final text = input?.trim() ?? '';
  if (payload == null || text.isEmpty) return false;
  String? chatId;
  try {
    chatId = (jsonDecode(payload) as Map)['chatId'] as String?;
  } catch (_) {
    // Older pipe-separated payload: type|chatId|statusId.
    final parts = payload.split('|');
    if (parts.length > 1) chatId = parts[1];
  }
  if (chatId == null || chatId.isEmpty) return false;
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return false;
  final db = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: kFirestoreDatabaseId,
  );
  // Same shape as ChatRepository.sendText.
  await db.collection('chats').doc(chatId).collection('messages').doc().set({
    'senderId': uid,
    'type': 'text',
    'text': filterContent(text).text,
    'createdAt': FieldValue.serverTimestamp(),
    'deliveredTo': <String, dynamic>{},
    'readBy': <String, dynamic>{},
    'reactions': <String, dynamic>{},
  });
  return true;
}

/// A Reply typed while the app is in the background or closed (Android, and
/// iOS for notifications the app drew itself).
@pragma('vm:entry-point')
Future<void> notificationBackgroundResponse(NotificationResponse r) async {
  if (r.actionId != kReplyAction) return;
  WidgetsFlutterBinding.ensureInitialized();
  ui.DartPluginRegistrant.ensureInitialized();
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    await sendNotificationReply(r.payload, r.input);
  } catch (e) {
    debugPrint('[push] notification reply failed: $e');
  }
}
