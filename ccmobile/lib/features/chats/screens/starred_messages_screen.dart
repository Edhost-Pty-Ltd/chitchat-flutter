import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/highlight_text.dart';
import '../../../core/widgets/ios_chrome.dart' show groupedCard;
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/state_views.dart';
import '../../profile/providers/display_name.dart';
import '../data/starred_repository.dart';
import '../domain/chat_models.dart';
import '../domain/starred_message.dart';
import '../providers/chat_providers.dart';
import '../widgets/chat_tile.dart' show chatTitle;

/// Starred messages: my private copies, grouped by chat, newest first.
/// With [chatId]: only that chat's (from its info screen).
class StarredMessagesScreen extends ConsumerStatefulWidget {
  const StarredMessagesScreen({super.key, this.chatId});
  final String? chatId;

  @override
  ConsumerState<StarredMessagesScreen> createState() => _StarredMessagesScreenState();
}

class _StarredMessagesScreenState extends ConsumerState<StarredMessagesScreen> {
  String _query = '';

  /// Opens the chat at the message. A chat I am no longer in has nothing to
  /// open: the saved copy shows instead.
  void _open(StarredMessage s) {
    final inChat = ref.read(inboxProvider).value?.any((e) => e.chatId == s.chatId) ?? false;
    if (!inChat) {
      showStarredDetail(context, s);
      return;
    }
    ref.read(pendingJumpProvider.notifier).state = (chatId: s.chatId, messageId: s.id);
    if (ResponsiveLayout.showsSplit(context)) {
      ref.read(selectedChatProvider.notifier).state = s.chatId;
      context.go(Routes.chats);
    } else {
      context.push(Routes.chat(s.chatId));
    }
  }

  Future<void> _unstar(StarredMessage s) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    try {
      await ref.read(starredRepositoryProvider).unstar(uid, s.id);
      if (mounted) showSnack(context, 'Removed from starred');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _actions(StarredMessage s) async {
    final v = await showChoiceSheet<String>(
      context,
      choices: const [
        Choice('open', 'Go to message', icon: Ionicons.chatbubbleOutline),
        Choice('view', 'View saved copy', icon: Ionicons.documentTextOutline),
        Choice('unstar', 'Unstar', icon: Ionicons.starOutline, destructive: true),
      ],
    );
    if (!mounted || v == null) return;
    switch (v) {
      case 'open':
        _open(s);
      case 'view':
        await showStarredDetail(context, s);
      case 'unstar':
        await _unstar(s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final starred = ref.watch(starredProvider);
    final scheme = Theme.of(context).colorScheme;
    final scoped = widget.chatId != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Starred messages')),
      body: ReadableWidth(
        child: AsyncValueView(
          value: starred,
          onRetry: () => ref.invalidate(starredProvider),
          data: (all) {
            final mine = scoped ? all.where((s) => s.chatId == widget.chatId).toList() : all;
            if (mine.isEmpty) return _StarredEmpty(scoped: scoped);
            final shown = mine.where((s) => s.matches(_query)).toList();
            // Chats in the order of their newest starred message.
            final groups = <String, List<StarredMessage>>{};
            for (final s in shown) {
              groups.putIfAbsent(s.chatId, () => []).add(s);
            }
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v.trim()),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search starred messages',
                      prefixIcon: const Icon(Ionicons.searchOutline, size: 20),
                      filled: true,
                      isDense: true,
                      fillColor: scheme.onSurface.withValues(alpha: 0.06),
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                Expanded(
                  child: shown.isEmpty
                      ? EmptyState(
                          icon: Ionicons.searchOutline,
                          title: 'No starred messages match',
                          message: 'Try a different word.',
                        )
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 32),
                          children: [
                            for (final g in groups.entries) ...[
                              if (!scoped) _ChatHeader(chatId: g.key, count: g.value.length),
                              for (final s in g.value)
                                _StarredCard(
                                  key: ValueKey('star_${s.id}'),
                                  message: s,
                                  query: _query,
                                  onTap: () => _open(s),
                                  onLongPress: () => _actions(s),
                                  onUnstar: () => _unstar(s),
                                ),
                            ],
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ChatHeader extends ConsumerWidget {
  const _ChatHeader({required this.chatId, required this.count});
  final String chatId;
  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final entry = ref.watch(inboxProvider).value?.where((e) => e.chatId == chatId).firstOrNull;
    final t = entry == null ? (title: 'Chat', photoPath: null as String?) : chatTitle(ref, entry);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Row(
        children: [
          Avatar(name: t.title, photoPath: t.photoPath, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              t.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Text('$count', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _StarredCard extends ConsumerWidget {
  const _StarredCard({
    super.key,
    required this.message,
    required this.query,
    required this.onTap,
    required this.onLongPress,
    required this.onUnstar,
  });
  final StarredMessage message;
  final String query;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onUnstar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final s = message;
    final me = ref.watch(currentUidProvider);
    final sender = s.senderId == me ? 'You' : ref.watch(displayNameProvider(s.senderId));
    final at = s.createdAt ?? s.starredAt;
    final hasText = (s.text ?? '').trim().isNotEmpty;
    return Dismissible(
      key: ValueKey('dismiss_${s.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onUnstar(),
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        padding: const EdgeInsets.only(right: 22),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(color: scheme.error, borderRadius: BorderRadius.circular(18)),
        child: Icon(Ionicons.star, color: scheme.onError),
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        decoration: BoxDecoration(
          color: groupedCard(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        sender,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: scheme.primary),
                      ),
                    ),
                    if (at != null) Text(chatListStamp(at), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    const SizedBox(width: 6),
                    const Icon(Ionicons.star, size: 13, color: Color(0xFFF5B301)),
                  ],
                ),
                const SizedBox(height: 6),
                if (s.hasMedia) ...[
                  Row(
                    children: [
                      Icon(_icon(s.type), size: 18, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Expanded(
                        child: HighlightText(
                          s.typeLabel,
                          query: query,
                          maxLines: 1,
                          style: TextStyle(fontSize: 14.5, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  if (hasText) const SizedBox(height: 4),
                ],
                if (hasText)
                  HighlightText(
                    s.text!.trim(),
                    query: query,
                    maxLines: 4,
                    style: const TextStyle(fontSize: 15.5, height: 1.3),
                  )
                else if (!s.hasMedia)
                  Text(s.typeLabel, style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static IconData _icon(MessageType t) => switch (t) {
        MessageType.image => Ionicons.imageOutline,
        MessageType.video => Ionicons.videocamOutline,
        MessageType.voice => Ionicons.micOutline,
        _ => Ionicons.documentOutline,
      };
}

class _StarredEmpty extends StatelessWidget {
  const _StarredEmpty({required this.scoped});
  final bool scoped;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Gap.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 104,
              height: 104,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFFE08A), Color(0xFFF5B301)],
                ),
              ),
              child: const Icon(Ionicons.star, size: 50, color: Colors.white),
            ),
            const SizedBox(height: 22),
            Text(
              scoped ? 'Nothing starred in this chat' : 'No starred messages',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text(
              'Hold a message and choose Star to keep it here. '
              'Starred messages stay on your account after the chat clears them after 72 hours.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, height: 1.4, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// The saved copy of a starred message (when the original is gone).
Future<void> showStarredDetail(BuildContext context, StarredMessage s) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _StarredDetail(message: s),
    );

class _StarredDetail extends ConsumerWidget {
  const _StarredDetail({required this.message});
  final StarredMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final s = message;
    final me = ref.watch(currentUidProvider);
    final sender = s.senderId == me ? 'You' : ref.watch(displayNameProvider(s.senderId));
    final at = s.createdAt;
    final text = (s.text ?? '').trim();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Ionicons.star, size: 16, color: Color(0xFFF5B301)),
                const SizedBox(width: 8),
                Expanded(child: Text(sender, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                if (at != null) Text(formatTimestamp(at), style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 14),
            if (s.hasMedia)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(s.typeLabel, style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
              ),
            if (text.isNotEmpty) SelectableText(text, style: const TextStyle(fontSize: 16.5, height: 1.35)),
            const SizedBox(height: 14),
            Text(
              'Saved copy. The original message is no longer in the chat.',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (text.isNotEmpty)
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Ionicons.copyOutline, size: 18),
                      label: const Text('Copy'),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: text));
                        if (context.mounted) showSnack(context, 'Copied');
                      },
                    ),
                  ),
                if (text.isNotEmpty) const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Ionicons.starOutline, size: 18),
                    label: const Text('Unstar'),
                    onPressed: () async {
                      final uid = ref.read(currentUidProvider);
                      Navigator.of(context).pop();
                      if (uid != null) await ref.read(starredRepositoryProvider).unstar(uid, s.id);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
