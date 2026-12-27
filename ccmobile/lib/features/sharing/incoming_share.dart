import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_handler/share_handler.dart';

import '../../core/platform/platform_info.dart';
import '../../core/storage/app_image_cache.dart';

// ─── Incoming share state ──────────────────────────────────────────────────────
// When another app shares to ChitChat (Android share sheet or iOS Share
// Extension) the payload lands here via share_handler. The IncomingShareWatcher
// starts at app start; the IncomingShareListener widget shows the sheet.

class IncomingShareWatcher {
  IncomingShareWatcher(this._ref);
  final Ref _ref;
  StreamSubscription<SharedMedia>? _sub;
  Timer? _retryTimer;
  int _retryCount = 0;

  void start() {
    // share_handler only exists on Android and iOS.
    if (!PlatformInfo.isAndroid && !PlatformInfo.isIOS) return;
    print('[IncomingShareWatcher] ========================================');
    print('[IncomingShareWatcher] Starting IncomingShareWatcher');
    print('[IncomingShareWatcher] Current time: ${DateTime.now()}');
    print('[IncomingShareWatcher] Platform: ${Platform.operatingSystem}');
    print('[IncomingShareWatcher] ========================================');

    // Check immediately
    _checkInitialMedia();

    // Also retry a few times in case the data arrives with delay
    _retryTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _retryCount++;
      print(
        '[IncomingShareWatcher] ⏰ Scheduled retry check #$_retryCount (${DateTime.now()})',
      );
      _checkInitialMedia();

      if (_retryCount >= 5) {
        timer.cancel();
        print(
          '[IncomingShareWatcher] ⏹️  Stopped retry checks after 5 attempts',
        );
      }
    });

    // Items shared while the app is already open.
    print(
      '[IncomingShareWatcher] 📡 Setting up shared media stream listener...',
    );
    _sub = ShareHandler.instance.sharedMediaStream.listen(
      (media) {
        print(
          '[IncomingShareWatcher] ========================================',
        );
        print('[IncomingShareWatcher] 📨 Stream received media!');
        print(
          '[IncomingShareWatcher] Attachments: ${media.attachments?.length ?? 0}',
        );
        print('[IncomingShareWatcher] Content: ${media.content}');
        print(
          '[IncomingShareWatcher] ========================================',
        );
        _notify(media);
        _retryTimer?.cancel(); // Stop retrying once we get media
      },
      onError: (e, stackTrace) {
        print(
          '[IncomingShareWatcher] ========================================',
        );
        print('[IncomingShareWatcher] ❌ Stream ERROR: $e');
        print('[IncomingShareWatcher] StackTrace: $stackTrace');
        print(
          '[IncomingShareWatcher] ========================================',
        );
      },
    );
    print(
      '[IncomingShareWatcher] ✅ Started successfully - listening for shares',
    );
  }

  void _checkInitialMedia() {
    if (!PlatformInfo.isAndroid && !PlatformInfo.isIOS) return;
    ShareHandler.instance
        .getInitialSharedMedia()
        .then((media) {
          print(
            '[IncomingShareWatcher] ========================================',
          );
          print(
            '[IncomingShareWatcher] 🔍 Initial media check (#$_retryCount)',
          );
          print('[IncomingShareWatcher] Time: ${DateTime.now()}');

          if (media != null) {
            print('[IncomingShareWatcher] ✅ FOUND MEDIA!');
            print(
              '[IncomingShareWatcher] Attachments: ${media.attachments?.length ?? 0}',
            );
            if (media.attachments != null && media.attachments!.isNotEmpty) {
              for (var i = 0; i < media.attachments!.length; i++) {
                final att = media.attachments![i];
                print(
                  '[IncomingShareWatcher]   Attachment $i: type=${att?.type}, path=${att?.path}',
                );
              }
            }
            print('[IncomingShareWatcher] Content: ${media.content}');
            print(
              '[IncomingShareWatcher] ========================================',
            );

            _notify(media);
            ShareHandler.instance.resetInitialSharedMedia().catchError((e) {
              print(
                '[IncomingShareWatcher] ⚠️  Error resetting initial media: $e',
              );
            });
            _retryTimer?.cancel(); // Stop retrying once we get media
          } else {
            print(
              '[IncomingShareWatcher] ⏳ No media found yet (null response)',
            );
            print(
              '[IncomingShareWatcher] ========================================',
            );
          }
        })
        .catchError((e, stackTrace) {
          print(
            '[IncomingShareWatcher] ========================================',
          );
          print('[IncomingShareWatcher] ❌ ERROR checking initial media:');
          print('[IncomingShareWatcher] Error: $e');
          print('[IncomingShareWatcher] Type: ${e.runtimeType}');
          print('[IncomingShareWatcher] StackTrace: $stackTrace');
          print(
            '[IncomingShareWatcher] ========================================',
          );
        });
  }

  void _notify(SharedMedia media) {
    print('[IncomingShareWatcher] ========================================');
    print('[IncomingShareWatcher] 📢 NOTIFYING listeners with shared media');
    print(
      '[IncomingShareWatcher] This should trigger IncomingShareListener to show modal',
    );
    print('[IncomingShareWatcher] ========================================');
    _ref.read(incomingShareProvider.notifier).set(media);
  }

  void dispose() {
    _sub?.cancel();
    _retryTimer?.cancel();
  }
}

final incomingShareWatcherProvider = Provider<IncomingShareWatcher>((ref) {
  final w = IncomingShareWatcher(ref);
  ref.onDispose(w.dispose);
  // Also check for initial media when provider is first read
  Future.microtask(() async {
    w._checkInitialMedia();
    // Android: read the shortcut target from the launch intent once.
    await ref.read(shortcutTargetProvider.notifier).init();
  });
  return w;
});

class _IncomingShareNotifier extends Notifier<SharedMedia?> {
  @override
  SharedMedia? build() => null;
  void set(SharedMedia m) => state = m;
  void clear() => state = null;
}

final incomingShareProvider =
    NotifierProvider<_IncomingShareNotifier, SharedMedia?>(
      _IncomingShareNotifier.new,
    );

// ─── Shortcut pre-selected target ─────────────────────────────────────────────
// When the user taps a Direct Share shortcut in the Android Sharesheet, the
// intent carries a shortcut_chat_id extra. We read it here and expose it so
// IncomingShareSheet can send directly without showing the picker.

class _ShortcutTarget {
  const _ShortcutTarget({
    required this.chatId,
    required this.uid,
    required this.name,
  });
  final String chatId;
  final String uid;
  final String name;
}

class _ShortcutTargetNotifier extends Notifier<_ShortcutTarget?> {
  static const _ch = MethodChannel('chitchat/shortcut_target');

  @override
  _ShortcutTarget? build() => null;

  /// Call once at startup to pick up a target from the launch intent.
  Future<void> init() async {
    if (!Platform.isAndroid) return;
    try {
      // Stream: target pushed by onNewIntent while app is already open.
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'shortcutTarget') {
          final m = Map<String, dynamic>.from(call.arguments as Map);
          _set(m);
        }
      });
      // Cold start: Flutter engine just launched from the shortcut intent.
      final initial = await _ch.invokeMethod<Map>('getInitial');
      if (initial != null) _set(Map<String, dynamic>.from(initial));
    } catch (_) {}
  }

  void _set(Map<String, dynamic> m) {
    final chatId = m['chatId'] as String? ?? '';
    if (chatId.isEmpty) return;
    state = _ShortcutTarget(
      chatId: chatId,
      uid: m['uid'] as String? ?? '',
      name: m['name'] as String? ?? '',
    );
  }

  void clear() => state = null;
}

final shortcutTargetProvider =
    NotifierProvider<_ShortcutTargetNotifier, _ShortcutTarget?>(
      _ShortcutTargetNotifier.new,
    );

// ─── Donate send-message interactions (iOS contacts row) ───────────────────────
// share_handler.recordSentMessage() donates an INSendMessageIntent so iOS
// surfaces the contact in the share sheet faces row. Called after every send.

Future<void> donateSendMessage({
  required String conversationId,
  required String recipientName,
  String? recipientUid,
  String? avatarPath,
}) async {
  if (!Platform.isIOS) return;
  try {
    await ShareHandler.instance.recordSentMessage(
      conversationIdentifier: conversationId,
      conversationName: recipientName,
      conversationImageFilePath: avatarPath,
      serviceName: 'ChitChat',
    );
  } catch (_) {}
}

// IntentDonationChannel (AppDelegate.swift): an INSendMessageIntent per
// conversation, so iOS puts the person (or group) in the share sheet's
// people row, like WhatsApp: their saved name, photo and phone number.
const _kDonateChannel = 'com.edhost.chitchat/intent_donate';

/// Donate one conversation. [avatarPath] is a Storage path: the photo is
/// read from the image cache when it is there (no download).
Future<void> donateConversation({
  required String conversationId,
  required String name,
  bool isGroup = false,
  String? phone,
  String? uid,
  String? avatarPath,
}) async {
  if (!Platform.isIOS || name.trim().isEmpty) return;
  Uint8List? avatar;
  if (avatarPath != null && avatarPath.isNotEmpty) {
    try {
      final f = await appImageCache.getFileFromCache(avatarPath);
      if (f != null) avatar = await f.file.readAsBytes();
    } catch (_) {}
  }
  try {
    await const MethodChannel(_kDonateChannel).invokeMethod<void>('donate', {
      'conversationId': conversationId,
      'name': name.trim(),
      'isGroup': isGroup,
      'phone': phone ?? '',
      'uid': uid ?? '',
      'avatar': ?avatar,
    });
  } catch (_) {}
}

/// Older call sites: one person, by uid.
Future<void> donateWithAvatar({
  required String recipientUid,
  required String recipientName,
  required String conversationId,
  String? avatarUrl,
  String? phone,
  bool isGroup = false,
}) =>
    donateConversation(
      conversationId: conversationId,
      name: recipientName,
      isGroup: isGroup,
      phone: phone,
      uid: recipientUid,
      avatarPath: avatarUrl,
    );
