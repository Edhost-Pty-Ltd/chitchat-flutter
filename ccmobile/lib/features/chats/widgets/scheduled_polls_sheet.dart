import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/chat_repository.dart';
import '../domain/poll_results.dart';
import '../providers/poll_providers.dart';
import 'poll_sheet.dart' show pollWhen;

/// A thin bar above the composer when I have polls waiting to be posted in
/// this chat. Tap it to see them and cancel any.
class ScheduledPollsBar extends ConsumerWidget {
  const ScheduledPollsBar({super.key, required this.chatId});
  final String chatId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(scheduledPollsProvider(chatId)).value ?? const <ScheduledPoll>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final next = list.first;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
      child: InkWell(
        onTap: () => showScheduledPolls(context, chatId),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
          child: Row(
            children: [
              Icon(Icons.schedule_send_outlined, size: 18, color: scheme.primary),
              Gap.w8,
              Expanded(
                child: Text(
                  list.length == 1 ? 'Scheduled poll · ${pollWhen(next.sendAt)}' : '${list.length} scheduled polls · next ${pollWhen(next.sendAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
              Icon(Icons.chevron_right, size: 20, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showScheduledPolls(BuildContext context, String chatId) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ScheduledPollsList(chatId: chatId),
    );

class ScheduledPollsList extends ConsumerWidget {
  const ScheduledPollsList({super.key, required this.chatId});
  final String chatId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final list = ref.watch(scheduledPollsProvider(chatId)).value ?? const <ScheduledPoll>[];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.lg),
          children: [
            Text('Scheduled polls', style: theme.textTheme.titleLarge),
            Gap.h4,
            Text(
              'They are posted for you at the time shown. Only you can see this list.',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            Gap.h12,
            if (list.isEmpty)
              const Padding(padding: EdgeInsets.all(Gap.xl), child: Center(child: Text('Nothing scheduled')))
            else
              for (final s in list)
                Card(
                  margin: const EdgeInsets.only(bottom: Gap.sm),
                  elevation: 0,
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  child: ListTile(
                    leading: const Icon(Icons.schedule_send_outlined),
                    title: Text(s.poll.question, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('Posts ${pollWhen(s.sendAt)} · ${s.poll.options.length} options'),
                    trailing: IconButton(
                      tooltip: 'Cancel this poll',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        final ok = await confirm(
                          context,
                          title: 'Cancel this scheduled poll?',
                          message: 'It will not be posted.',
                          confirmLabel: 'Cancel poll',
                          destructive: true,
                        );
                        if (!ok || !context.mounted) return;
                        try {
                          await ref.read(chatRepositoryProvider).cancelScheduledPoll(chatId, s.id);
                        } catch (e) {
                          if (context.mounted) showError(context, e);
                        }
                      },
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
