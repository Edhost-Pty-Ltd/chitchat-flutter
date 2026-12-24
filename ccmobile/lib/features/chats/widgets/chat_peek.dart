import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/avatar.dart';
import '../domain/chat_models.dart';
import '../providers/chat_providers.dart';
import 'chat_tile.dart' show chatTitle;
import 'chat_wallpaper.dart';
import 'message_bubble.dart';

/// Size of the long-press chat preview for this screen.
Size chatPeekSize(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  final w = (s.width - 32).clamp(240.0, 460.0);
  return Size(w, (s.height * 0.42).clamp(220.0, 380.0));
}

/// Long-press peek of a chat (WhatsApp iOS): the contact name over its last
/// few messages on the chat wallpaper, shown above the glass action menu.
/// Laid out at the card's own width so bubbles never overflow, and wrapped
/// in Material so text is styled (the menu route has no Scaffold).
class ChatPeekPreview extends ConsumerWidget {
  const ChatPeekPreview({super.key, required this.entry, required this.size});

  final InboxEntry entry;
  final Size size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(currentUidProvider);
    final t = chatTitle(ref, entry);
    final scheme = Theme.of(context).colorScheme;
    // Newest first from the provider; the last few, oldest at the top.
    final recent = (ref.watch(messagesProvider(entry.chatId)).value ?? const <ChatMessage>[])
        .where((m) => !m.deletedFor.contains(uid))
        .take(8)
        .toList()
        .reversed
        .toList();
    final others = entry.otherUid == null ? const <String>[] : [entry.otherUid!];

    return Material(
      color: Colors.transparent,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(size: size, padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero),
          child: Stack(fit: StackFit.expand, children: [
            ChatWallpaper(tint: scheme.primary),
            Column(children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                color: scheme.surface.withValues(alpha: 0.92),
                child: Row(children: [
                  Avatar(name: t.title, photoPath: t.photoPath, isGroup: entry.isGroup, size: 32),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                ]),
              ),
              Expanded(
                child: recent.isEmpty
                    ? Center(
                        child: Text(
                          entry.lastMessage?.text ?? 'No messages yet',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      )
                    : ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.bottomCenter,
                          maxHeight: double.infinity,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              for (final m in recent)
                                MessageBubble(
                                  message: m,
                                  isMine: m.senderId == uid,
                                  otherMembers: others,
                                  showSender: entry.isGroup,
                                  onLongPress: () {},
                                ),
                            ]),
                          ),
                        ),
                      ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
