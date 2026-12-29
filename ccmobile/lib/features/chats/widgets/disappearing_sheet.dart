import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';
import '../domain/disappearing.dart';

/// "Disappearing messages" row for a chat's info screen: shows the current
/// timer and opens the picker.
class DisappearingTile extends ConsumerWidget {
  const DisappearingTile({super.key, required this.info, required this.me});
  final ChatInfo info;
  final String me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sec = info.disappearAfterSec;
    return ListTile(
      leading: Icon(sec > 0 ? Icons.timer : Icons.timer_outlined),
      title: const Text('Disappearing messages'),
      subtitle: Text(disappearLabel(sec)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showDisappearingSheet(context, ref, info: info, me: me),
    );
  }
}

/// Who may change the timer: anyone in a one-to-one chat, admins in a group.
bool canSetDisappearing(ChatInfo info, String me) => !info.isGroup || info.isAdmin(me);

/// The picker. Saves through the setDisappearingTimer callable, which also
/// posts "X turned on disappearing messages" in the chat.
Future<void> showDisappearingSheet(
  BuildContext context,
  WidgetRef ref, {
  required ChatInfo info,
  required String me,
}) async {
  final picked = await showAppSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (_) => DisappearingSheet(
      current: info.disappearAfterSec,
      canEdit: canSetDisappearing(info, me),
      isGroup: info.isGroup,
    ),
  );
  if (picked == null || picked == info.disappearAfterSec || !context.mounted) return;
  // runWithProgress shows the error if the server refuses.
  await runWithProgress(context, () => ref.read(chatRepositoryProvider).setDisappearingTimer(info.id, picked));
}

class DisappearingSheet extends StatelessWidget {
  const DisappearingSheet({
    super.key,
    required this.current,
    required this.canEdit,
    required this.isGroup,
    this.forNewChats = false,
  });
  final int current;
  final bool canEdit;
  final bool isGroup;

  /// Settings > Privacy: the timer new chats start with.
  final bool forNewChats;

  static String _hint(int seconds) => switch (seconds) {
        0 => 'Messages are deleted from our servers after 72 hours.',
        3600 => 'New messages disappear 1 hour after they are sent.',
        21600 => 'New messages disappear 6 hours after they are sent.',
        _ => 'New messages disappear 24 hours after they are sent.',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(Icons.timer_outlined, color: scheme.primary, size: 28),
              ),
            ),
            Gap.h12,
            Text('Disappearing messages', textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
            Gap.h8,
            Text(
              forNewChats
                  ? 'New chats you start begin with this timer. Chats you already have are not changed.'
                  : 'New messages in this chat are deleted for everyone after the time you choose. '
                      'Messages already sent are not changed.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (!canEdit) ...[
              Gap.h12,
              _Banner(text: isGroup ? 'Only group admins can change this.' : 'You cannot change this.'),
            ],
            Gap.h16,
            for (final seconds in kDisappearChoices)
              Padding(
                padding: const EdgeInsets.only(bottom: Gap.sm),
                child: _ChoiceCard(
                  label: disappearLabel(seconds),
                  hint: _hint(seconds),
                  selected: seconds == current,
                  enabled: canEdit,
                  onTap: () => Navigator.pop(context, seconds),
                ),
              ),
            Gap.h4,
            Text(
              'People can still copy, screenshot or forward messages before they disappear.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.label,
    required this.hint,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });
  final String label;
  final String hint;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: '$label. $hint',
      child: Material(
        color: selected ? scheme.primary.withValues(alpha: 0.10) : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(Radii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.md),
          onTap: enabled ? onTap : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.md),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.md),
              border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 1.5),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Opacity(
                    opacity: enabled || selected ? 1 : 0.5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        Gap.h4,
                        Text(hint, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ),
                if (selected) Icon(Icons.check_circle, color: scheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(Radii.sm)),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 18, color: scheme.onSurfaceVariant),
          Gap.w8,
          Expanded(child: Text(text, style: TextStyle(color: scheme.onSurfaceVariant))),
        ],
      ),
    );
  }
}

/// Settings > Privacy: pick the timer new chats start with. Null if dismissed.
Future<int?> pickDefaultDisappearing(BuildContext context, int current) => showAppSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DisappearingSheet(current: current, canEdit: true, isGroup: false, forNewChats: true),
    );
