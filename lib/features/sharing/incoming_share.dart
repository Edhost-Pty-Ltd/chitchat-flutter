import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_handler/share_handler.dart';

// ─── Incoming share state ──────────────────────────────────────────────────────
// When another app shares to ChitChat (Android share sheet or iOS Share
// Extension) the payload lands here via share_handler. The IncomingShareWatcher
// starts at app start; the IncomingShareListener widget shows the sheet.

class IncomingShareWatcher {
  IncomingShareWatcher(this._ref);
  final Ref _ref;
  StreamSubscription<SharedMedia>? _sub;

  void start() {
    print('[IncomingShareWatcher] Starting...');
    // Items shared while the app was closed.
    ShareHandler.instance.getInitialSharedMedia().then((media) {
      print('[IncomingShareWatcher] Initial media: ${media != null ? "Found ${media.attachments?.length ?? 0} attachments, content: ${media.content}" : "null"}');
      if (media != null) {
        _notify(media);
        ShareHandler.instance.resetInitialSharedMedia().catchError((_) {});
      }
    }).catchError((e) {
      print('[IncomingShareWatcher] Error getting initial media: $e');
    });

    // Items shared while the app is already open.
    _sub = ShareHandler.instance.sharedMediaStream.listen((media) {
      print('[IncomingShareWatcher] Stream media: ${media.attachments?.length ?? 0} attachments, content: ${media.content}');
      _notify(media);
    }, onError: (e) {
      print('[IncomingShareWatcher] Stream error: $e');
    });
    print('[IncomingShareWatcher] Started successfully');
  }

  void _notify(SharedMedia media) {
    print('[IncomingShareWatcher] Notifying with media...');
    _ref.read(incomingShareProvider.notifier).set(media);
  }

  void dispose() => _sub?.cancel();
}

final incomingShareWatcherProvider = Provider<IncomingShareWatcher>((ref) {
  final w = IncomingShareWatcher(ref);
  ref.onDispose(w.dispose);
  return w;
});

class _IncomingShareNotifier extends Notifier<SharedMedia?> {
  @override
  SharedMedia? build() => null;
  void set(SharedMedia m) => state = m;
  void clear() => state = null;
}

final incomingShareProvider =
    NotifierProvider<_IncomingShareNotifier, SharedMedia?>(_IncomingShareNotifier.new);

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

// IntentDonationChannel: native Swift avatar donation for richer previews.
const _kDonateChannel = 'com.edhost.chitchat/intent_donate';

Future<void> donateWithAvatar({
  required String recipientUid,
  required String recipientName,
  required String conversationId,
  String? avatarUrl,
}) async {
  if (!Platform.isIOS) return;
  try {
    final channel = MethodChannel(_kDonateChannel);
    await channel.invokeMethod<void>('donate', {
      'uid': recipientUid,
      'name': recipientName,
      'avatarUrl': avatarUrl ?? '',
      'conversationId': conversationId,
    });
  } catch (_) {}
}
