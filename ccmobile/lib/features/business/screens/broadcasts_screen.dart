import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../contacts/widgets/contact_picker.dart';
import '../data/business_repository.dart';

String _recipientNames(WidgetRef ref, List<String> uids) {
  if (uids.isEmpty) return 'No recipients';
  final names = ref.watch(contactsProvider).value?.namesByUid ?? const {};
  final shown = uids.take(3).map((u) => names[u] ?? 'Contact').toList();
  final extra = uids.length - shown.length;
  return shown.join(', ') + (extra > 0 ? ' +$extra more' : '');
}

/// Broadcast lists (RN BroadcastScreen, Business only). Each recipient gets
/// the message as a private one-to-one message (functions sendBroadcast).
class BroadcastsScreen extends ConsumerWidget {
  const BroadcastsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(broadcastListsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Broadcast lists'),
        actions: [IconButton(tooltip: 'New list', icon: const Icon(Icons.add_rounded), onPressed: () => editBroadcastList(context, ref, null))],
      ),
      body: AsyncValueView(
        value: lists,
        onRetry: () => ref.invalidate(broadcastListsProvider),
        isEmpty: (l) => l.isEmpty,
        empty: const EmptyState(
          icon: Icons.campaign_outlined,
          title: 'No broadcast lists yet',
          message: 'Create a list to send one message to multiple contacts at once. Each recipient gets it as a private message.',
        ),
        data: (all) => ListView.separated(
          padding: const EdgeInsets.only(bottom: 96),
          itemCount: all.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final l = all[i];
            return ListTile(
              leading: CircleAvatar(child: const Icon(Icons.campaign)),
              title: Text(l.name),
              subtitle: Text(
                '${l.recipients.length} recipient${l.recipients.length == 1 ? '' : 's'} · ${l.lastSentAt == null ? 'Never sent' : chatListStamp(l.lastSentAt)}'
                '${l.lastMessage != null ? '\n${l.lastMessage}' : ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              isThreeLine: l.lastMessage != null,
              onTap: () => context.push(Routes.broadcast(l.id)),
              trailing: GlassMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'edit') return editBroadcastList(context, ref, l);
                  final ok = await confirm(
                    context,
                    title: 'Delete "${l.name}"?',
                    message: "This will permanently remove the list. Messages already sent won't be affected.",
                    confirmLabel: 'Delete',
                    destructive: true,
                  );
                  if (ok && context.mounted) {
                    await runWithProgress(context, () => ref.read(businessRepositoryProvider).deleteBroadcast(ref.read(currentUidProvider)!, l.id));
                  }
                },
                items: () => const [
                  GlassMenuItem('edit', 'Edit', icon: Icons.edit_outlined),
                  GlassMenuItem('delete', 'Delete', icon: Icons.delete_outline_rounded, destructive: true, groupStart: true),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Create or edit a list: name, then recipients.
Future<void> editBroadcastList(BuildContext context, WidgetRef ref, BroadcastList? list) async {
  final name = await promptText(context, title: list == null ? 'New broadcast list' : 'List name', initial: list?.name, hint: 'e.g. VIP Customers, Promotions…', maxLength: 80, confirmLabel: 'Next');
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  final recipients = await pickContacts(context, title: 'Select recipients', initial: list?.recipients ?? const [], doneLabel: list == null ? 'Create' : 'Save');
  if (recipients == null || !context.mounted) return;
  if (recipients.length > 256) {
    showSnack(context, 'A broadcast list can have up to 256 recipients.', error: true);
    return;
  }
  await runWithProgress(
    context,
    () => ref.read(businessRepositoryProvider).saveBroadcast(ref.read(currentUidProvider)!, id: list?.id, name: name.trim(), recipients: recipients),
  );
}

/// Compose and send to one list.
class BroadcastComposeScreen extends ConsumerStatefulWidget {
  const BroadcastComposeScreen({super.key, required this.listId});

  final String listId;

  @override
  ConsumerState<BroadcastComposeScreen> createState() => _BroadcastComposeScreenState();
}

class _BroadcastComposeScreenState extends ConsumerState<BroadcastComposeScreen> {
  final _message = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send(BroadcastList list) async {
    final text = _message.text.trim();
    if (text.isEmpty) return;
    if (list.recipients.isEmpty) {
      showSnack(context, 'Select at least one contact.', error: true);
      return;
    }
    setState(() => _sending = true);
    try {
      final r = await ref.read(businessRepositoryProvider).sendBroadcast(list.id, text);
      if (!mounted) return;
      _message.clear();
      await showAdaptiveDialog<void>(
        context: context,
        builder: (c) => AlertDialog.adaptive(
          title: const Text('Broadcast sent'),
          content: Text('Sent to ${r.sent} contact${r.sent == 1 ? '' : 's'}.${r.skipped > 0 ? ' ${r.skipped} could not receive it.' : ''}'),
          actions: [adaptiveOk(c)],
        ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = (ref.watch(broadcastListsProvider).value ?? const []).where((l) => l.id == widget.listId).firstOrNull;
    if (list == null) {
      return Scaffold(appBar: AppBar(), body: const LoadingView());
    }
    final canSend = _message.text.trim().isNotEmpty && !_sending;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(list.name),
          Text('${list.recipients.length} recipient${list.recipients.length == 1 ? '' : 's'}', style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gap.lg),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.people_outline),
            title: Text('${list.recipients.length} recipient${list.recipients.length == 1 ? '' : 's'}'),
            subtitle: Text(_recipientNames(ref, list.recipients), maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.edit_outlined),
            onTap: _sending ? null : () => editBroadcastList(context, ref, list),
          ),
          Gap.h12,
          TextField(
            controller: _message,
            autofocus: true,
            minLines: 5,
            maxLines: 10,
            maxLength: 2000,
            enabled: !_sending,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'Type your announcement…'),
          ),
          Gap.h8,
          Text('Each contact receives this as a private message. No one sees who else received it.', style: Theme.of(context).textTheme.bodySmall),
          Gap.h24,
          FilledButton.icon(
            onPressed: canSend ? () => _send(list) : null,
            icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator.adaptive(strokeWidth: 2)) : const Icon(Icons.campaign),
            label: Text('Broadcast to ${list.recipients.length} contact${list.recipients.length == 1 ? '' : 's'}'),
          ),
        ],
      ),
    );
  }
}
