import '../../safety/chat_safety_banner.dart';
import '../domain/message_status.dart';
import 'delivery_ticks.dart';
import '../../../core/widgets/highlight_text.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../status/widgets/status_avatar.dart';
import '../../business/data/business_repository.dart';
import '../../../core/theme/app_colors.dart';
import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/utils/formatters.dart';
import '../../calls/providers/call_controller.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/presence_service.dart';
import '../domain/chat_models.dart';
import '../providers/chat_providers.dart';
import '../providers/drafts.dart';
import '../../calendar/data/calendar_chat.dart' show isCalendarAccount;
import '../../auth/data/alerts_chat.dart' show isAlertsAccount;
import '../../calendar/widgets/calendar_account.dart';

/// Title / photo of a chat for the current user.
({String title, String? photoPath}) chatTitle(WidgetRef ref, InboxEntry e) {
  if (e.isGroup) return (title: e.title ?? 'Group', photoPath: e.photoPath);
  final other = e.otherUid;
  if (other == null) return (title: 'Unknown', photoPath: null);
  final profile = ref.watch(userProfileProvider(other)).value;
  final name = ref.watch(displayNameProvider(other));
  // My own chat (notes, meeting reminders): "Name (You)", WhatsApp.
  if (other == ref.watch(currentUidProvider)) {
    return (
      title: '${name.isEmpty ? 'Me' : name} (You)',
      photoPath: profile?.photoPath,
    );
  }
  return (
    title: name.isEmpty ? 'Loading...' : name,
    photoPath: profile?.photoPath,
  );
}

class ChatTile extends ConsumerWidget {
  const ChatTile({
    super.key,
    required this.entry,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.showDivider = false,
    this.highlight = '',
  });

  /// Search text: shown in bold where it appears in the name and the message.
  final String highlight;
  final InboxEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;

  /// Thin line under the row, starting at the text (WhatsApp).
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final me = ref.watch(currentUidProvider);
    final t = chatTitle(ref, entry);
    final official =
        isCalendarAccount(entry.otherUid) || isAlertsAccount(entry.otherUid);
    final typing = ref.watch(typingProvider(entry.chatId)).value ?? const {};
    final recording =
        ref.watch(recordingProvider(entry.chatId)).value ?? const {};
    // Online dot: only when their privacy lets me read it (database rules).
    final online =
        !entry.isGroup &&
        entry.otherUid != null &&
        entry.otherUid != me &&
        (ref.watch(presenceProvider(entry.otherUid!)).value?.online ?? false);
    final last = entry.lastMessage;
    final unread = entry.unreadCount > 0;
    final mine = last != null && last.senderId == me;
    final labels = ref.watch(brandProvider).features.chatLabels
        ? (ref.watch(chatLabelsProvider).value ?? const <ChatLabel>[])
              .where((l) => l.chatIds.contains(entry.chatId))
              .toList()
        : const <ChatLabel>[];
    final activeCall = entry.otherUid == null
        ? null
        : ref.watch(activeCallWithProvider(entry.otherUid!));

    Widget subtitle;
    if (activeCall != null) {
      const green = Color(0xFF25D366);
      subtitle = Row(
        children: [
          Icon(
            activeCall.isVideo ? Icons.videocam_rounded : Icons.call_rounded,
            size: 16,
            color: green,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${activeCall.isVideo ? 'Video' : 'Voice'} call',
                    style: const TextStyle(
                      color: green,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(
                    text: ' • In call',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    } else if (entry.removed) {
      subtitle = const Text("You're no longer a participant", maxLines: 1);
    } else if (recording.isNotEmpty) {
      subtitle = Row(
        children: [
          Icon(Icons.mic_rounded, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 3),
          Text(
            entry.isGroup
                ? '${recording.length == 1 ? 'Someone is' : '${recording.length} people are'} recording audio...'
                : 'recording audio...',
            maxLines: 1,
            style: TextStyle(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    } else if (typing.isNotEmpty) {
      subtitle = Text(
        entry.isGroup
            ? '${typing.length == 1 ? 'Someone is' : '${typing.length} people are'} typing...'
            : 'typing...',
        maxLines: 1,
        style: TextStyle(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      );
    } else if (ref.watch(chatDraftProvider(entry.chatId)) case final draft?) {
      // Typed here and not sent (WhatsApp): "Draft: ..." until it is.
      subtitle = Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: 'Draft: ',
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: draft.replaceAll('\n', ' '),
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    } else if (_showReaction(entry)) {
      // WhatsApp: the latest reaction until a newer message arrives.
      final r = entry.lastReaction!;
      final muted = theme.colorScheme.onSurfaceVariant;
      final byMe = r.by == me;
      final who = entry.isGroup && !byMe
          ? ref.watch(displayNameProvider(r.by))
          : '';
      final text = byMe
          ? 'You reacted ${r.emoji} to "${r.snippet.isEmpty ? 'a message' : r.snippet}"'
          // Same words as the notification.
          : '${who.isNotEmpty ? '$who: ' : ''}Reacted ${r.emoji} to your message';
      subtitle = Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: muted),
      );
    } else if (last == null) {
      subtitle = Text(
        entry.isGroup ? 'Group created' : 'Tap to start chatting',
        maxLines: 1,
      );
    } else {
      final sender = entry.isGroup && !mine && last.senderId != 'system'
          ? ref.watch(displayNameProvider(last.senderId))
          : null;
      final muted = theme.colorScheme.onSurfaceVariant;
      // A reply to a status: the status icon (as on the Updates tab) first.
      final typeIcon = last.statusReply
          ? Ionicons.aperture
          : switch (last.type) {
              'image' => Icons.photo_camera_rounded,
              'video' => Icons.videocam_rounded,
              'voice' => Icons.mic_rounded,
              'sticker' => Icons.sticky_note_2_outlined,
              'gif' => Icons.gif_box_outlined,
              'file' => Icons.insert_drive_file_rounded,
              'location' => Icons.location_on_rounded,
              'contact' => Icons.person_rounded,
              'poll' => Icons.poll_outlined,
              'reminder' => Icons.alarm_rounded,
              'call' =>
                last.text.toLowerCase().startsWith('missed')
                    ? (last.text.toLowerCase().contains('video')
                          ? Icons.missed_video_call_rounded
                          : Icons.phone_missed_rounded)
                    : (last.text.toLowerCase().contains('video')
                          ? Icons.videocam_rounded
                          : (mine
                                ? Icons.call_made_rounded
                                : Icons.call_received_rounded)),
              'catalog' || 'order' => Icons.shopping_bag_outlined,
              'deleted' => Icons.block_rounded,
              _ => null,
            };
      subtitle = Row(
        children: [
          // Mentioned and not read yet: "@" before the message.
          if (entry.mentioned && entry.unreadCount > 0 && entry.isGroup)
            Text(
              '@ ',
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
          if (sender != null && sender.isNotEmpty)
            Text('~$sender: ', style: TextStyle(color: muted)),
          // The real state of my latest message, the same as its bubble.
          if (mine &&
              last.type != 'deleted' &&
              last.type != 'call' &&
              entry.otherUid != me) ...[
            DeliveryTicks(lastMessageStatus(ref, entry), size: 17),
            const SizedBox(width: 3),
          ],
          if (typeIcon != null) ...[
            Icon(
              typeIcon,
              size: 16,
              color:
                  last.type == 'call' &&
                      last.text.toLowerCase().startsWith('missed')
                  ? AppColors.danger
                  : muted,
            ),
            const SizedBox(width: 3),
          ],
          Expanded(
            child: HighlightText(
              last.text,
              query: highlight,
              style: TextStyle(
                fontStyle: last.type == 'deleted'
                    ? FontStyle.italic
                    : FontStyle.normal,
                color: muted,
              ),
            ),
          ),
        ],
      );
    }

    final brandColor = theme.colorScheme.primary;
    void open() {
      if (activeCall != null) {
        ref.read(callControllerProvider.notifier).reopen();
        return;
      }
      onTap();
    }

    return Material(
      color: selected ? brandColor.withValues(alpha: 0.08) : Colors.transparent,
      child: InkWell(
        onTap: open,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              // Own tap target: unseen statuses play, else the photo opens.
              if (official)
                const CalendarAvatar(size: 54)
              else
                StatusAvatar(
                  uid: entry.isGroup ? null : entry.otherUid,
                  name: t.title,
                  photoPath: t.photoPath,
                  isGroup: entry.isGroup,
                  size: 54,
                  online: online,
                  heroTag: 'avatar-${entry.otherUid ?? entry.chatId}',
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(0, 11, 16, 11),
                  decoration: BoxDecoration(
                    border: showDivider
                        ? Border(
                            bottom: BorderSide(
                              color: theme.dividerColor.withValues(alpha: 0.45),
                              width: 0.5,
                            ),
                          )
                        : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Name (and badge) take all the free space, so every
                      // time sits flush at the right end, sent or received.
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: highlight.isEmpty
                                      ? Text(
                                          t.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 16.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.2,
                                          ),
                                        )
                                      // Searching: the name in normal weight, the match bold.
                                      : HighlightText(
                                          t.title,
                                          query: highlight,
                                          style: const TextStyle(
                                            fontSize: 16.5,
                                            fontWeight: FontWeight.w500,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                ),
                                if (official) const VerifiedBadge(),
                                if (!official &&
                                    !entry.isGroup &&
                                    entry.otherUid != null &&
                                    (ref
                                            .watch(
                                              userProfileProvider(
                                                entry.otherUid!,
                                              ),
                                            )
                                            .value
                                            ?.verifiedBusiness ??
                                        false))
                                  const Padding(
                                    padding: EdgeInsets.only(left: 4),
                                    child: BusinessVerifiedBadge(size: 15),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            chatListStamp(
                              _showReaction(entry)
                                  ? entry.lastReaction!.at
                                  : (last?.at ?? entry.updatedAt),
                            ),
                            style: TextStyle(
                              fontSize: 13.5,
                              color: unread && !entry.isMuted
                                  ? brandColor
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight: unread
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: DefaultTextStyle.merge(
                              style: const TextStyle(fontSize: 15),
                              // Countdown to the next meeting or reminder.
                              child: official
                                  ? CalendarCountdown(fallback: subtitle)
                                  : subtitle,
                            ),
                          ),
                          if (entry.isMuted) ...[
                            const SizedBox(width: 6),
                            Icon(
                              Icons.volume_off_rounded,
                              size: 17,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ],
                          if (entry.pinned) ...[
                            const SizedBox(width: 6),
                            Transform.rotate(
                              angle: 0.6,
                              child: Icon(
                                Icons.push_pin_rounded,
                                size: 17,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          // @mentioned in this group (WhatsApp): an "@" before the count.
                          if (unread && entry.mentioned && entry.isGroup) ...[
                            const SizedBox(width: 8),
                            Container(
                              width: 21,
                              height: 21,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: brandColor,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '@',
                                style: TextStyle(
                                  color: theme.colorScheme.onPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                          if (unread) ...[
                            const SizedBox(width: 8),
                            Container(
                              constraints: const BoxConstraints(minWidth: 21),
                              height: 21,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: entry.isMuted
                                    ? theme.colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.6)
                                    : brandColor,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Text(
                                entry.unreadCount > 99
                                    ? '99+'
                                    : '${entry.unreadCount}',
                                style: TextStyle(
                                  color: theme.colorScheme.onPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (labels.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final l in labels)
                                _LabelChip(title: l.title),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small uppercase label tag under a chat (business labels, e.g. FAVORITES).
class _LabelChip extends StatelessWidget {
  const _LabelChip({required this.title});
  final String title;

  static const _colours = [
    Color(0xFFD63384),
    Color(0xFF3E92CC),
    Color(0xFF22C55E),
    Color(0xFFF59E0B),
    Color(0xFF8E5CD9),
    Color(0xFF14B8A6),
  ];

  @override
  Widget build(BuildContext context) {
    final c = _colours[title.toLowerCase().hashCode.abs() % _colours.length];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: Color.lerp(c, Colors.white, 0.35),
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// The reaction is newer than the last message (a later message replaces it).
bool _showReaction(InboxEntry e) {
  final r = e.lastReaction;
  if (r == null) return false;
  final reactedAt = r.at;
  final lastAt = e.lastMessage?.at;
  if (reactedAt == null) return false;
  return lastAt == null || reactedAt.isAfter(lastAt);
}
