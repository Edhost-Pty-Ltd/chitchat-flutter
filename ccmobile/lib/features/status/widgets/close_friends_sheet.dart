import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../contacts/widgets/contact_picker.dart';
import '../../profile/providers/display_name.dart';
import '../data/status_repository.dart';

/// "Close friends": a list of people for statuses meant for them only. It
/// is private and separate from the status privacy lists. Opens the member
/// picker; returns the saved list, or null when cancelled.
Future<List<String>?> editCloseFriends(BuildContext context, WidgetRef ref) async {
  final uid = ref.read(currentUidProvider);
  if (uid == null) return null;
  final repo = ref.read(statusRepositoryProvider);
  final current = await repo.closeFriends(uid).catchError((_) => <String>[]);
  if (!context.mounted) return null;
  final picked = await pickContacts(
    context,
    title: 'Close friends',
    initial: current,
    minSelection: 0,
    doneLabel: 'Save',
  );
  if (picked == null) return null;
  try {
    await repo.saveCloseFriends(uid, picked);
  } catch (e) {
    if (context.mounted) showError(context, e);
    return null;
  }
  return picked;
}

/// Manage the Close friends list (from Status privacy).
Future<void> showCloseFriendsSheet(BuildContext context) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _CloseFriendsSheet(),
    );

const kCloseFriendsGreen = Color(0xFF22C55E);

class _CloseFriendsSheet extends ConsumerWidget {
  const _CloseFriendsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final friends = ref.watch(closeFriendsProvider).value ?? const <String>[];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.35,
      maxChildSize: 0.92,
      builder: (context, scroll) => Column(children: [
        Container(
          width: 56,
          height: 56,
          decoration: const BoxDecoration(color: kCloseFriendsGreen, shape: BoxShape.circle),
          child: const Icon(Icons.star_rounded, color: Colors.white, size: 30),
        ),
        Gap.h8,
        Text('Close friends', style: theme.textTheme.titleLarge),
        Gap.h4,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
          child: Text(
            'Only these people see statuses you share with Close friends. They see a green ring. Nobody is told they are on the list.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ),
        Gap.h12,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
          child: FilledButton.icon(
            onPressed: () => editCloseFriends(context, ref),
            icon: Icon(friends.isEmpty ? Icons.person_add_alt_1_rounded : Icons.edit_rounded),
            label: Text(friends.isEmpty ? 'Add people' : 'Edit list (${friends.length})'),
          ),
        ),
        Gap.h8,
        Expanded(
          child: friends.isEmpty
              ? Center(child: Text('Your list is empty.', style: theme.textTheme.bodyMedium))
              : ListView.builder(
                  controller: scroll,
                  itemCount: friends.length,
                  itemBuilder: (context, i) => _Member(uid: friends[i]),
                ),
        ),
      ]),
    );
  }
}

class _Member extends ConsumerWidget {
  const _Member({required this.uid});
  final String uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider(uid));
    return ListTile(
      leading: Avatar(name: name, size: 40),
      title: Text(name),
      trailing: IconButton(
        tooltip: 'Remove',
        icon: const Icon(Icons.close_rounded),
        onPressed: () async {
          final me = ref.read(currentUidProvider);
          if (me == null) return;
          final list = [...(ref.read(closeFriendsProvider).value ?? const <String>[])]..remove(uid);
          try {
            await ref.read(statusRepositoryProvider).saveCloseFriends(me, list);
          } catch (e) {
            if (context.mounted) showError(context, e);
          }
        },
      ),
    );
  }
}
