import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/domain/user_profile.dart';
import '../../status/widgets/status_privacy_sheet.dart';

/// Settings > Privacy (RN PrivacySettingsScreen).
///
/// Where each choice is enforced: profile photo by storage.rules, about by
/// matchContacts, groups by createGroup/updateGroup, calls by startCall.
/// Last seen lives in the Realtime Database, which any signed-in user may
/// read, so it offers only Everyone or Nobody (Nobody stops publishing it).
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(mySettingsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: AsyncValueView(
        value: settings,
        onRetry: () => ref.invalidate(mySettingsProvider),
        data: (s) {
          final p = s.privacy;
          Future<void> save(PrivacySettings next) async {
            try {
              await ref.read(profileRepositoryProvider).updatePrivacy(ref.read(currentUidProvider)!, next);
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          }

          Future<void> pick(String title, PrivacyLevel current, List<PrivacyLevel> options, void Function(PrivacyLevel) apply) async {
            final v = await showModalBottomSheet<PrivacyLevel>(
              context: context,
              builder: (c) => SafeArea(
                child: RadioGroup<PrivacyLevel>(
                  groupValue: current,
                  onChanged: (v) => Navigator.pop(c, v),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(title: Text(title, style: Theme.of(c).textTheme.titleMedium)),
                    for (final o in options) RadioListTile<PrivacyLevel>.adaptive(value: o, title: Text(o.label)),
                  ]),
                ),
              ),
            );
            if (v != null && v != current) apply(v);
          }

          const all = PrivacyLevel.values;
          final lastSeen = p.lastSeen == PrivacyLevel.nobody ? PrivacyLevel.nobody : PrivacyLevel.everyone;
          return ListView(
            children: [
              const SectionHeader('WHO CAN SEE'),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('Last seen & online'),
                subtitle: Text(lastSeen.label),
                onTap: () => pick('Last seen & online', lastSeen, const [PrivacyLevel.everyone, PrivacyLevel.nobody], (v) => save(p.copyWith(lastSeen: v))),
              ),
              ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: const Text('Profile photo'),
                subtitle: Text(p.profilePhoto.label),
                onTap: () => pick('Profile photo', p.profilePhoto, all, (v) => save(p.copyWith(profilePhoto: v))),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('About'),
                subtitle: Text(p.about.label),
                onTap: () => pick('About', p.about, all, (v) => save(p.copyWith(about: v))),
              ),
              ListTile(
                leading: const Icon(Icons.donut_large_outlined),
                title: const Text('Status'),
                subtitle: Text(statusPrivacyLabel(p)),
                onTap: () => showStatusPrivacySheet(context),
              ),
              ListTile(
                leading: const Icon(Icons.group_outlined),
                title: const Text('Add me to groups'),
                subtitle: Text(p.groups.label),
                onTap: () => pick('Who can add me to groups', p.groups, all, (v) => save(p.copyWith(groups: v))),
              ),
              ListTile(
                leading: const Icon(Icons.call_outlined),
                title: const Text('Can call me'),
                subtitle: Text(p.calls.label),
                onTap: () => pick('Who can call me', p.calls, all, (v) => save(p.copyWith(calls: v))),
              ),
              const SectionHeader('MESSAGES'),
              SwitchListTile.adaptive(
                secondary: const Icon(Icons.done_all),
                title: const Text('Read receipts'),
                subtitle: Text(p.readReceipts ? "On — contacts see when you've read their messages" : "Off — people won't see when you've read their messages"),
                value: p.readReceipts,
                onChanged: (v) async {
                  if (!v) {
                    final ok = await confirm(
                      context,
                      title: 'Turn off read receipts?',
                      message: "People won't see when you've read their messages.",
                      confirmLabel: 'Turn off',
                    );
                    if (!ok) return;
                  }
                  await save(p.copyWith(readReceipts: v));
                },
              ),
              const ListTile(
                leading: Icon(Icons.timer_outlined),
                title: Text('Disappearing messages'),
                subtitle: Text('Messages are deleted from our servers 72 hours after they are sent'),
              ),
              const SectionHeader('ADVANCED'),
              ListTile(
                leading: const Icon(Icons.block),
                title: const Text('Blocked contacts'),
                subtitle: Text('${ref.watch(blockedIdsProvider).length} blocked'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(Routes.blocked),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Settings > Privacy > Blocked (RN BlockedContactsScreen).
class BlockedScreen extends ConsumerWidget {
  const BlockedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blocked = ref.watch(blockedUsersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked contacts')),
      body: AsyncValueView(
        value: blocked,
        onRetry: () => ref.invalidate(blockedUsersProvider),
        isEmpty: (l) => l.isEmpty,
        empty: const EmptyState(
          icon: Icons.block,
          title: 'No blocked contacts',
          message: "You won't receive calls or messages from blocked contacts.",
        ),
        data: (list) => ListView(
          children: [
            for (final b in list)
              ListTile(
                leading: Avatar(name: b.displayName ?? '', photoPath: b.photoPath, size: 44),
                title: Text(b.displayName?.isNotEmpty == true ? b.displayName! : prettyPhone(b.phoneNumber)),
                subtitle: Text(_blockedWhen(b.blockedAt)),
                trailing: TextButton(
                  onPressed: () async {
                    final name = b.displayName ?? 'this contact';
                    final ok = await confirm(
                      context,
                      title: 'Unblock contact',
                      message: "Unblock $name? You'll be able to send and receive messages from this contact again.",
                      confirmLabel: 'Unblock',
                    );
                    if (!ok || !context.mounted) return;
                    await runWithProgress(context, () => ref.read(profileRepositoryProvider).unblock(ref.read(currentUidProvider)!, b.uid));
                    if (context.mounted) showSnack(context, '$name has been unblocked.');
                  },
                  child: const Text('Unblock'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _blockedWhen(DateTime? t) {
    if (t == null) return 'Blocked';
    final days = DateTime.now().difference(t).inDays;
    if (days == 0) return 'Blocked today';
    if (days == 1) return 'Blocked yesterday';
    return 'Blocked ${daySeparator(t)}';
  }
}
