import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../domain/chat_models.dart';
import '../domain/message_status.dart';
import '../providers/chat_providers.dart';
import 'delivery_ticks.dart';
import '../../../core/widgets/app_sheet.dart';

/// Message info for one of my messages (long press > Info), live: when it
/// was sent, delivered and read (and played, for a voice message). One-to-one:
/// one timeline. Groups: who read it, who has it, who does not yet.
/// Read times follow the same privacy as the ticks (message_status.dart).
Future<void> showMessageInfo(BuildContext context, ChatMessage message, ChatInfo info) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MessageInfo(message: message, info: info),
    );

class _MessageInfo extends ConsumerWidget {
  const _MessageInfo({required this.message, required this.info});
  final ChatMessage message;
  final ChatInfo info;

  static String _when(DateTime? t) => t == null ? '' : '${chatListStamp(t)}${chatListStamp(t).contains(':') ? '' : ', ${timeOfDay(t)}'}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider) ?? '';
    // The live copy (receipts keep arriving while this is open).
    final live = (ref.watch(messagesProvider(message.chatId)).value ?? const <ChatMessage>[])
            .where((m) => m.id == message.id)
            .firstOrNull ??
        message;
    final others = info.members.where((u) => u != me).toList();
    final shareReads = ref.watch(myReadReceiptsProvider);
    final status = myMessageStatus(ref, live, others, group: info.isGroup);
    final voice = live.type == MessageType.voice;
    final theme = Theme.of(context);
    final soft = theme.colorScheme.onSurfaceVariant;
    final preview = switch (live.type) {
      MessageType.image => '📷 Photo${(live.text ?? '').isNotEmpty ? ' · ${live.text}' : ''}',
      MessageType.video => '🎥 Video${(live.text ?? '').isNotEmpty ? ' · ${live.text}' : ''}',
      MessageType.voice => '🎤 Voice message',
      MessageType.sticker => 'Sticker',
      MessageType.file => '📎 ${live.media?.fileName ?? 'Document'}',
      MessageType.tasks => '📝 ${live.tasks?['title'] ?? 'Task list'}',
      MessageType.reminder => '⏰ ${live.reminder?['title'] ?? 'Reminder'}',
      _ => live.text ?? '',
    };

    Widget row(IconData icon, Color colour, String label, String value) => ListTile(
          dense: true,
          leading: Icon(icon, color: colour),
          title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          trailing: Text(value.isEmpty ? '—' : value, style: TextStyle(color: soft)),
        );

    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: Text('Message info', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      ),
      Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Text(preview, maxLines: 4, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Text(timeOfDay(live.createdAt), style: TextStyle(color: soft, fontSize: 12)),
          const SizedBox(width: 3),
          DeliveryTicks(status, size: 16),
        ]),
      ),
    ];

    if (!info.isGroup) {
      final other = others.firstOrNull;
      final delivered = other == null ? null : (live.deliveredTo[other] ?? live.readBy[other]);
      // With my read receipts off I do not see theirs (WhatsApp two-way rule).
      final read = other == null || !shareReads ? null : live.readBy[other];
      final played = other == null ? null : (live.playedBy[other] ?? live.openedBy[other]);
      children.addAll([
        row(Icons.check_rounded, soft, 'Sent', live.pending ? 'Sending…' : _when(live.createdAt)),
        row(Icons.done_all_rounded, soft, 'Delivered', _when(delivered)),
        row(Icons.done_all_rounded, AppColors.read, 'Read', read != null ? _when(read) : (shareReads ? '' : 'Hidden')),
        if (voice) row(Icons.mic_rounded, AppColors.read, 'Played', _when(played)),
      ]);
      if (!shareReads) {
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Text('Your read receipts are off, so you do not see when others read your messages in one-to-one chats.',
              style: theme.textTheme.bodySmall?.copyWith(color: soft)),
        ));
      }
    } else {
      final readers = others.where((u) => live.readBy.containsKey(u)).toList()
        ..sort((a, b) => live.readBy[b]!.compareTo(live.readBy[a]!));
      final delivered = others.where((u) => !live.readBy.containsKey(u) && live.deliveredTo.containsKey(u)).toList();
      final waiting = others.where((u) => !live.readBy.containsKey(u) && !live.deliveredTo.containsKey(u)).toList();
      final players = voice ? others.where((u) => live.playedBy.containsKey(u)).toList() : const <String>[];
      Widget section(String title, IconData icon, Color colour, List<String> uids, DateTime? Function(String) at) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(children: [
                  Icon(icon, size: 18, color: colour),
                  const SizedBox(width: 8),
                  Text('$title · ${uids.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
              for (final u in uids) _Person(uid: u, trailing: _when(at(u))),
            ],
          );
      children.addAll([
        row(Icons.check_rounded, soft, 'Sent', live.pending ? 'Sending…' : _when(live.createdAt)),
        if (players.isNotEmpty) section('Played by', Icons.mic_rounded, AppColors.read, players, (u) => live.playedBy[u]),
        section('Read by', Icons.done_all_rounded, AppColors.read, readers, (u) => live.readBy[u]),
        section('Delivered to', Icons.done_all_rounded, soft, delivered, (u) => live.deliveredTo[u]),
        if (waiting.isNotEmpty) section('Not delivered yet', Icons.check_rounded, soft, waiting, (_) => null),
        const SizedBox(height: 16),
      ]);
    }
    return SafeArea(child: ListView(shrinkWrap: true, children: children));
  }
}

class _Person extends ConsumerWidget {
  const _Person({required this.uid, required this.trailing});
  final String uid;
  final String trailing;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider(uid));
    final photo = ref.watch(userProfileProvider(uid)).value?.photoPath;
    return ListTile(
      dense: true,
      leading: Avatar(name: name, photoPath: photo, size: 36),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(trailing, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    );
  }
}
