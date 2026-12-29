import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../contacts/data/contacts_repository.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/state_views.dart';
import '../../security/data/account_security.dart';
import '../../security/widgets/security_widgets.dart';
import '../../chats/domain/disappearing.dart' show disappearLabel;
import '../../chats/widgets/disappearing_sheet.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/domain/user_profile.dart';
import '../../status/widgets/status_privacy_sheet.dart';
import 'last_seen_privacy_screen.dart';
import '../../../core/widgets/app_sheet.dart';

/// Settings > Privacy centre. Everything that decides who can reach you, what
/// they see, which devices are signed in and how your data is protected.
///
/// Where each choice is enforced: profile photo by storage.rules, about by
/// matchContacts, groups by createGroup/updateGroup, calls by startCall,
/// new chats by createDirectChat (message_privacy.ts).
/// Last seen and online: LastSeenPrivacyScreen (enforced by the Realtime
/// Database rules through the presence access lists).
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  static const _messageHelp = {
    PrivacyLevel.everyone: 'Anyone on ChitChat can start a chat with you.',
    PrivacyLevel.contacts: 'Only people who have you in their contacts, or who you already chat with. Everyone else sees that you only accept messages from contacts.',
    PrivacyLevel.nobody: 'Nobody can start a new chat with you. Chats you already have keep working.',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(mySettingsProvider);
    final security = ref.watch(securityStateProvider).value;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy centre')),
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

          Future<void> pick(String title, PrivacyLevel current, void Function(PrivacyLevel) apply, {Map<PrivacyLevel, String>? help}) async {
            final v = await showAppSheet<PrivacyLevel>(
              context: context,
              builder: (c) => SafeArea(
                child: RadioGroup<PrivacyLevel>(
                  groupValue: current,
                  onChanged: (v) => Navigator.pop(c, v),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(title: Text(title, style: Theme.of(c).textTheme.titleMedium)),
                    for (final o in PrivacyLevel.values)
                      RadioListTile<PrivacyLevel>.adaptive(value: o, title: Text(o.label), subtitle: help == null ? null : Text(help[o] ?? '')),
                  ]),
                ),
              ),
            );
            if (v != null && v != current) apply(v);
          }

          return ReadableWidth(
            child: ListView(
              padding: const EdgeInsets.only(top: Gap.sm, bottom: Gap.xxl),
              children: [
                _Hero(twoStepOn: security?.twoStepEnabled == true),
                const SecurityAlertBanner(),
                const SectionHeader('Who can...'),
                SettingsGroup(children: [
                  SettingsRow(
                    icon: Icons.chat_bubble_outline,
                    title: 'Message me',
                    subtitle: p.messages.label,
                    onTap: () => pick('Who can message me', p.messages, (v) => save(p.copyWith(messages: v)), help: _messageHelp),
                  ),
                  SettingsRow(
                    icon: Icons.call_outlined,
                    title: 'Call me',
                    subtitle: p.calls.label,
                    onTap: () => pick('Who can call me', p.calls, (v) => save(p.copyWith(calls: v))),
                  ),
                  SettingsRow(
                    icon: Icons.group_outlined,
                    title: 'Add me to groups',
                    subtitle: p.groups.label,
                    onTap: () => pick('Who can add me to groups', p.groups, (v) => save(p.copyWith(groups: v))),
                  ),
                  SettingsRow(
                    icon: Icons.account_circle_outlined,
                    title: 'See my profile photo',
                    subtitle: p.profilePhoto.label,
                    onTap: () => pick('Who can see my profile photo', p.profilePhoto, (v) => save(p.copyWith(profilePhoto: v))),
                  ),
                  SettingsRow(
                    icon: Icons.info_outline,
                    title: 'See my about',
                    subtitle: p.about.label,
                    onTap: () => pick('Who can see my about', p.about, (v) => save(p.copyWith(about: v))),
                  ),
                  SettingsRow(
                    icon: Icons.donut_large_outlined,
                    title: 'See my status',
                    subtitle: statusPrivacyLabel(p),
                    onTap: () => showStatusPrivacySheet(context),
                  ),
                  SettingsRow(
                    icon: Icons.schedule,
                    title: 'See my online and last seen',
                    subtitle: LastSeenPrivacyScreen.label(p),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LastSeenPrivacyScreen())),
                  ),
                ]),
                const SectionHeader('Messages'),
                SettingsGroup(children: [
                  SwitchListTile.adaptive(
                    secondary: const _Tile(Icons.done_all),
                    title: const Text('Read receipts'),
                    subtitle: Text(p.readReceipts
                        ? 'People you chat with can see when you have read their messages.'
                        : "Off. You won't send or see read receipts in one-to-one chats. Groups always have them."),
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
                  SettingsRow(
                    icon: Icons.timer_outlined,
                    title: 'Disappearing messages',
                    subtitle: p.defaultDisappearSec > 0
                        ? 'New chats start with ${disappearLabel(p.defaultDisappearSec)}'
                        : 'Off. Messages are deleted from our servers after 72 hours. You can set a timer for each chat.',
                    onTap: () async {
                      final v = await pickDefaultDisappearing(context, p.defaultDisappearSec);
                      if (v != null && v != p.defaultDisappearSec) await save(p.copyWith(defaultDisappearSec: v));
                    },
                  ),
                  SettingsRow(
                    icon: Icons.block,
                    title: 'Blocked users',
                    subtitle: '${ref.watch(blockedIdsProvider).length} blocked',
                    onTap: () => context.push(Routes.blocked),
                  ),
                ]),
                const SectionHeader('Sign-in and devices'),
                SettingsGroup(children: [
                  SettingsRow(
                    icon: Icons.devices_other_outlined,
                    title: 'Active sessions and connected devices',
                    subtitle: 'See, rename, hide or remove the devices on your account',
                    onTap: () => context.push(Routes.linkedDevices),
                  ),
                  SettingsRow(
                    icon: Icons.logout,
                    color: theme.colorScheme.error,
                    title: 'Log out of all other devices',
                    subtitle: 'Signs out every other phone and linked device. This one stays signed in.',
                    onTap: () => secureMyAccountFlow(context, ref),
                  ),
                  SettingsRow(
                    icon: Icons.pin_outlined,
                    title: 'Two-step verification',
                    subtitle: security?.twoStepEnabled == true ? 'On' : 'Off. Add a PIN for new phones.',
                    onTap: () => context.push(Routes.twoStep),
                  ),
                  SettingsRow(icon: Icons.history, title: 'Security activity', subtitle: 'Sign-ins and changes on your account', onTap: () => context.push(Routes.securityActivity)),
                  SettingsRow(icon: Icons.lock_reset, title: 'Account recovery', onTap: () => context.push(Routes.recovery)),
                  SettingsRow(icon: Icons.fingerprint, title: 'App lock', subtitle: 'PIN or Face ID to open this app', onTap: () => context.push(Routes.appSecurity)),
                ]),
                const SectionHeader('Your data'),
                SettingsGroup(children: [
                  SettingsRow(
                    icon: Icons.enhanced_encryption_outlined,
                    title: 'Encryption',
                    subtitle: 'How your messages and calls are protected',
                    onTap: () => context.push(Routes.encryption),
                  ),
                  SettingsRow(
                    icon: Icons.storage_outlined,
                    title: 'Data and permissions',
                    subtitle: 'What we store, what the app can use, export your data',
                    onTap: () => context.push(Routes.dataPermissions),
                  ),
                ]),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.primary;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
      child: Icon(icon, size: 20, color: c),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.twoStepOn});
  final bool twoStepOn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SoftCard(
      tint: theme.colorScheme.primary,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.shield_outlined, size: 34, color: theme.colorScheme.primary),
          Gap.w16,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('You are in control', style: theme.textTheme.titleMedium),
                Gap.h4,
                Text(
                  twoStepOn
                      ? 'Choose who can reach you and see your details. Two-step verification is protecting your number.'
                      : 'Choose who can reach you and see your details. Turn on two-step verification below for extra protection.',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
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
                leading: Avatar(name: _blockedName(ref, b), photoPath: b.photoPath, size: 44),
                title: Text(_blockedName(ref, b)),
                subtitle: Text(_blockedWhen(b.blockedAt)),
                trailing: TextButton(
                  onPressed: () async {
                    final name = _blockedName(ref, b);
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

/// A blocked person as this phone's contacts know them, else their number.
String _blockedName(WidgetRef ref, BlockedUser b) {
  final phone = b.phoneNumber;
  final saved = ref.watch(savedNameProvider(b.uid)) ??
      (phone == null ? null : ref.watch(contactsProvider).value?.namesByPhone[phone]);
  if (saved != null && saved.isNotEmpty) return saved;
  if (phone != null && phone.isNotEmpty) return prettyPhone(phone);
  return b.displayName?.isNotEmpty == true ? b.displayName! : 'this contact';
}
