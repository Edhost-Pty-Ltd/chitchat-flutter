import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../chats/domain/chat_models.dart';
import '../../chats/providers/chat_providers.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../widgets/in_app_banner.dart';
import 'in_app_notice.dart';
import 'push_service.dart';

/// Shows the in-app banner the moment a message or reaction reaches the
/// chat list, the same live Firestore listener that updates the Chats tab.
/// Pushes take longer (server → APNs/FCM → phone), so while the app is open
/// they are not used for chats (PushService._showInApp).
class InAppBannerWatcher {
  InAppBannerWatcher(this._ref);
  final Ref _ref;

  ProviderSubscription<AsyncValue<List<InboxEntry>>>? _inbox;
  String? _uid;

  /// Latest message id and reaction time seen per chat. The first list after
  /// start (or sign-in) only fills these: nothing is announced for messages
  /// that were already there.
  final _lastMessage = <String, String>{};
  final _lastReaction = <String, DateTime?>{};
  bool _seeded = false;

  void start() {
    _inbox ??= _ref.listen<AsyncValue<List<InboxEntry>>>(
      inboxProvider,
      (_, next) => _onInbox(next.value),
      fireImmediately: true,
    );
  }

  void _onInbox(List<InboxEntry>? entries) {
    final uid = _ref.read(currentUidProvider);
    if (uid != _uid) {
      _lastMessage.clear();
      _lastReaction.clear();
      _seeded = false;
      _uid = uid;
    }
    if (uid == null || entries == null) return;
    final announce = _seeded;
    _seeded = true;
    InAppNotice? latest;
    for (final e in entries) {
      final last = e.lastMessage;
      final seenMessage = _lastMessage[e.chatId];
      final seenReaction = _lastReaction[e.chatId];
      final known = _lastMessage.containsKey(e.chatId);
      if (last != null) _lastMessage[e.chatId] = last.id;
      _lastReaction[e.chatId] = e.lastReaction?.at;
      if (!announce || !_shouldAnnounce(e)) continue;

      // The server writes lastMessage and the unread bump together
      // (functions onMessageCreated), so a new incoming message has both.
      if (last != null &&
          last.id.isNotEmpty &&
          last.id != seenMessage &&
          last.senderId != uid &&
          last.senderId != 'system' &&
          e.unreadCount > 0) {
        latest = _notice(e, 'message', last.senderId, last.text);
        continue;
      }
      final r = e.lastReaction;
      if (known &&
          r != null &&
          r.by != uid &&
          r.at != null &&
          r.at != seenReaction) {
        latest = _notice(
          e,
          'reaction',
          r.by,
          'Reacted ${r.emoji} to your message',
        );
      }
    }
    if (latest != null) unawaited(InAppBanner.show(latest, _ref.read(goRouterProvider)));
  }

  bool _shouldAnnounce(InboxEntry e) {
    if (e.removed || e.hidden || e.isMuted) return false;
    // Only while the app is on screen; outside it the system notification shows.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    return e.chatId != _ref.read(pushServiceProvider).activeChatId;
  }

  /// Name and photo as the chat list shows them: the contact's saved name
  /// for direct chats; group name with "Sender: text" for groups.
  InAppNotice _notice(InboxEntry e, String type, String senderId, String text) {
    if (e.isGroup) {
      final who = _ref.read(displayNameProvider(senderId));
      return InAppNotice(
        type: type,
        chatId: e.chatId,
        title: e.title ?? 'Group',
        body: who.isEmpty ? text : '$who: $text',
        photoPath: e.photoPath,
        isGroup: true,
      );
    }
    final other = e.otherUid ?? senderId;
    final name = _ref.read(displayNameProvider(other));
    return InAppNotice(
      type: type,
      chatId: e.chatId,
      title: name.isEmpty ? 'New message' : name,
      body: text,
      photoPath: _ref.read(userProfileProvider(other)).value?.photoPath,
    );
  }

  void dispose() => _inbox?.close();
}

final inAppBannerWatcherProvider = Provider<InAppBannerWatcher>((ref) {
  final w = InAppBannerWatcher(ref);
  ref.onDispose(w.dispose);
  return w;
});
