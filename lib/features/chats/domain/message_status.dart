// ─── Message status (one source of truth) ─────────────────────────────────────
// Every tick in the app comes from here: the bubbles in Chat_Screen, the
// latest message in Chats_Screen and the Info sheet. The raw facts live on
// the message document (written by each recipient's own device, rules in
// firestore.rules):
//   createdAt            set by the server when it accepted the message (sent)
//   deliveredTo.{uid}    that person's device received it (delivered)
//   readBy.{uid}         that person read it and shares read receipts (read)
//   playedBy.{uid}       that person played the voice message
// Chats_Screen gets the same state through the sender's inbox row
// (lastStatus {id, status}, written by the onMessageUpdated function from
// these maps), so both screens show the same thing for the same message.
//
// Read receipts (WhatsApp):
// - In one-to-one chats, someone who turned them off sends none (the rules
//   reject readBy from them), and sees none: their own view stops at two
//   grey ticks ([visibleStatus]).
// - Groups always have read receipts, whatever the setting.
// - Voice messages always report "played", whatever the setting.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../profile/data/profile_repository.dart';
import 'chat_models.dart';

/// Order of the states: a message only moves forward.
int statusRank(MessageDeliveryState s) => switch (s) {
      MessageDeliveryState.failed => -1,
      MessageDeliveryState.sending => 0,
      MessageDeliveryState.sent => 1,
      MessageDeliveryState.delivered => 2,
      MessageDeliveryState.read => 3,
    };

/// The later of two states (a late "delivered" never undoes "read").
MessageDeliveryState laterStatus(MessageDeliveryState a, MessageDeliveryState b) =>
    statusRank(a) >= statusRank(b) ? a : b;

/// The state of an outgoing message from its receipt maps. Delivered and
/// read need every other member (one in a direct chat); a read also counts
/// as delivered, so the order holds even if the delivered write was lost.
MessageDeliveryState rawStatus({
  required bool pending,
  required bool acceptedByServer,
  required List<String> others,
  required Map<String, Object?> deliveredTo,
  required Map<String, Object?> readBy,
}) {
  if (pending || !acceptedByServer) return MessageDeliveryState.sending;
  if (others.isEmpty) return MessageDeliveryState.sent;
  if (others.every(readBy.containsKey)) return MessageDeliveryState.read;
  if (others.every((u) => deliveredTo.containsKey(u) || readBy.containsKey(u))) return MessageDeliveryState.delivered;
  return MessageDeliveryState.sent;
}

/// What I am allowed to see: with my read receipts off, a one-to-one chat
/// never shows me blue ticks (WhatsApp's two-way rule). Groups always do.
MessageDeliveryState visibleStatus(MessageDeliveryState raw, {required bool group, required bool myReadReceipts}) {
  if (!group && !myReadReceipts && raw == MessageDeliveryState.read) return MessageDeliveryState.delivered;
  return raw;
}

/// lastStatus.status on an inbox row (delivered | read). Missing: the
/// server accepted the message (it wrote the row), so sent.
MessageDeliveryState parseStatus(String? v) => switch (v) {
      'read' => MessageDeliveryState.read,
      'delivered' => MessageDeliveryState.delivered,
      _ => MessageDeliveryState.sent,
    };

/// My read-receipt setting (on unless I turned it off).
final myReadReceiptsProvider = Provider<bool>(
  (ref) => ref.watch(mySettingsProvider).value?.privacy.readReceipts ?? true,
);

/// The ticks I see on my own [m] in a chat with [others].
MessageDeliveryState myMessageStatus(WidgetRef ref, ChatMessage m, List<String> others, {required bool group}) =>
    visibleStatus(m.deliveryState(others), group: group, myReadReceipts: ref.watch(myReadReceiptsProvider));

/// The ticks on the latest message in the chat list (my message only).
MessageDeliveryState lastMessageStatus(WidgetRef ref, InboxEntry e) => visibleStatus(
      parseStatus(e.lastStatusId != null && e.lastStatusId == e.lastMessage?.id ? e.lastStatus : null),
      group: e.isGroup,
      myReadReceipts: ref.watch(myReadReceiptsProvider),
    );
