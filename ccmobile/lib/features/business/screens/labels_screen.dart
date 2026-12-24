import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/swipe_delete.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../chats/providers/chat_providers.dart';
import '../../chats/widgets/chat_tile.dart';
import '../data/business_repository.dart';

/// Chat labels (RN ChatLabelManagerSheet). A label is a tab on the Chats
/// screen holding the chats put under it.
class LabelsScreen extends ConsumerWidget {
  const LabelsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = ref.watch(chatLabelsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chat labels'),
        actions: [IconButton(tooltip: 'New label', icon: const Icon(Icons.add_rounded), onPressed: () => _edit(context, ref, null))],
      ),
      body: AsyncValueView(
        value: labels,
        onRetry: () => ref.invalidate(chatLabelsProvider),
        isEmpty: (l) => l.isEmpty,
        empty: const EmptyState(
          icon: Icons.label_outline,
          title: 'No chat labels yet',
          message: 'Create a label to group chats you care about into their own tab.',
        ),
        data: (all) => ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            for (final l in all)
              SwipeToDelete(
                key: ValueKey(l.id),
                onDelete: () async {
                  final ok = await confirm(context, title: 'Delete chat label?', message: '"${l.title}" will be removed. This does not delete any chats.', confirmLabel: 'Delete', destructive: true);
                  if (ok && context.mounted) {
                    await runWithProgress(context, () => ref.read(businessRepositoryProvider).deleteLabel(ref.read(currentUidProvider)!, l.id));
                  }
                },
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.label)),
                  title: Text(l.title),
                  subtitle: Text('${l.chatIds.length} chat${l.chatIds.length == 1 ? '' : 's'}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _edit(context, ref, l),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, ChatLabel? label) async {
    final title = await promptText(context, title: label == null ? 'New label' : 'Label title', initial: label?.title, hint: 'Label title (e.g. Family, Work, VIP)', maxLength: 40, confirmLabel: 'Next');
    if (title == null || title.trim().isEmpty || !context.mounted) return;
    final chats = await Navigator.of(context).push<List<String>>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _ChatPicker(title: title.trim(), initial: label?.chatIds ?? const []),
    ));
    if (chats == null || !context.mounted) return;
    await runWithProgress(
      context,
      () => ref.read(businessRepositoryProvider).saveLabel(ref.read(currentUidProvider)!, id: label?.id, title: title.trim(), chatIds: chats),
    );
  }
}

class _ChatPicker extends ConsumerStatefulWidget {
  const _ChatPicker({required this.title, required this.initial});

  final String title;
  final List<String> initial;

  @override
  ConsumerState<_ChatPicker> createState() => _ChatPickerState();
}

class _ChatPickerState extends ConsumerState<_ChatPicker> {
  late final Set<String> _selected = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    final inbox = (ref.watch(inboxProvider).value ?? const []).where((e) => !e.hidden && !e.removed).toList();
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.title),
          Text('${_selected.length} selected', style: Theme.of(context).textTheme.bodySmall),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(context, _selected.toList()), child: const Text('Save'))],
      ),
      body: inbox.isEmpty
          ? const EmptyState(icon: Icons.forum_outlined, title: 'No chats yet')
          : ListView(
              children: [
                for (final e in inbox)
                  Builder(builder: (context) {
                    final t = chatTitle(ref, e);
                    return CheckboxListTile.adaptive(
                      value: _selected.contains(e.chatId),
                      onChanged: (v) => setState(() => v == true ? _selected.add(e.chatId) : _selected.remove(e.chatId)),
                      secondary: Avatar(name: t.title, photoPath: t.photoPath, size: 40, isGroup: e.isGroup),
                      title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(e.isGroup ? 'Group' : 'Chat'),
                    );
                  }),
              ],
            ),
    );
  }
}
