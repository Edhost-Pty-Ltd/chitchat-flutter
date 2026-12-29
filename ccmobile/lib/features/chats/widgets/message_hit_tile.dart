import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/highlight_text.dart';
import '../../profile/providers/display_name.dart';
import '../data/message_search.dart';
import '../domain/chat_models.dart';

/// A message found by the search: the chat, who wrote it, the text around
/// the match (in bold) and the day.
class MessageHitTile extends ConsumerWidget {
  const MessageHitTile({
    super.key,
    required this.message,
    required this.chatTitle,
    required this.query,
    required this.onTap,
    this.photoPath,
    this.isGroup = false,
  });

  final ChatMessage message;
  final String chatTitle;
  final String? photoPath;
  final bool isGroup;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final me = ref.watch(currentUidProvider);
    final mine = message.senderId == me;
    final sender = mine ? 'You' : ref.watch(displayNameProvider(message.senderId));
    final text = searchableText(message);
    final at = message.createdAt;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: Avatar(name: chatTitle, photoPath: photoPath, size: 46),
      title: Row(
        children: [
          Expanded(
            child: Text(
              chatTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          if (at != null) Text(chatListStamp(at), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        ],
      ),
      subtitle: Row(
        children: [
          if (message.type != MessageType.text) ...[
            Icon(Ionicons.documentOutline, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  if (mine || isGroup) TextSpan(text: '$sender: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                  ...highlightSpans(
                    snippetAround(text, query),
                    query,
                    match: TextStyle(fontWeight: FontWeight.w800, color: scheme.primary),
                  ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
            ),
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}
