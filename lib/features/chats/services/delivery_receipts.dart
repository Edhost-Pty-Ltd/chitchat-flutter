import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';
import '../providers/chat_providers.dart';

/// The second tick ("delivered") while the app is open on any screen, like
/// WhatsApp. Before, delivery was only marked when the recipient opened that
/// chat, so senders saw one tick while the other person was in the app.
///
/// Watches the chat list (already live): when a chat's last message is new
/// and from someone else, the messages since the last one handled are marked
/// delivered. Read receipts (blue ticks) still come only from the chat screen.
class DeliveryReceipts {
  DeliveryReceipts(this._ref);
  final Ref _ref;

  /// Last message handled per chat (id, and when it was sent).
  final _handled = <String, ({String id, DateTime at})>{};
  ProviderSubscription<AsyncValue<List<InboxEntry>>>? _inbox;
  String? _uid;

  /// On first sight of a chat (app start), how far back to look.
  static const _firstLook = Duration(days: 3);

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
      _handled.clear();
      _uid = uid;
    }
    if (uid == null || entries == null) return;
    for (final e in entries) {
      final last = e.lastMessage;
      final at = last?.at;
      if (last == null || at == null || e.removed) continue;
      if (last.senderId == uid || last.senderId == 'system' || last.id.isEmpty) continue;
      final before = _handled[e.chatId];
      if (before?.id == last.id) continue;
      _handled[e.chatId] = (id: last.id, at: at);
      // Nothing waiting on first sight: nothing to mark.
      if (before == null && e.unreadCount == 0) continue;
      final since = (before?.at ?? at.subtract(_firstLook)).subtract(const Duration(seconds: 1));
      _ref.read(chatRepositoryProvider).markDeliveredSince(e.chatId, uid, since).catchError((Object err) {
        debugPrint('[receipts] delivered ${e.chatId} failed: $err');
        _handled.remove(e.chatId); // try again on the next change
      });
    }
  }

  void dispose() => _inbox?.close();
}

final deliveryReceiptsProvider = Provider<DeliveryReceipts>((ref) {
  final d = DeliveryReceipts(ref);
  ref.onDispose(d.dispose);
  return d;
});
