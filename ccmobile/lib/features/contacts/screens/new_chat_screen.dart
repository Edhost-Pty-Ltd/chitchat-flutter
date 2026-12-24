
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/invite_links.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../calls/providers/call_controller.dart';
import '../../chats/data/chat_repository.dart';
import '../data/contacts_repository.dart';
import '../../../core/platform/platform_info.dart';

/// "New chat" (RN ChatsScreen SelectContactSheet) and, with [callMode],
/// the "New call" picker opened from the Calls tab.
class NewChatScreen extends ConsumerStatefulWidget {
  const NewChatScreen({super.key, this.callMode = false});

  final bool callMode;

  @override
  ConsumerState<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends ConsumerState<NewChatScreen> {
  String _query = '';
  bool _searching = false;

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider);
    final brand = ref.watch(brandProvider);
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Search contacts…', filled: false, border: InputBorder.none),
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              )
            : Text(widget.callMode ? 'New call' : 'Select contact'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              _query = '';
            }),
          ),
          IconButton(
            tooltip: 'Refresh contacts',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(contactsProvider.notifier).refresh(),
          ),
        ],
      ),
      body: AsyncValueView(
        value: contacts,
        onRetry: () => ref.read(contactsProvider.notifier).refresh(),
        data: (snap) {
          final q = _query;
          bool match(AppContact c) => q.isEmpty || c.name.toLowerCase().contains(q) || c.phone.contains(q);
          final onApp = snap.onApp.where(match).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          final invite = brand.features.smsInvite ? snap.toInvite.where(match).toList() : const <AppContact>[];
          return RefreshIndicator.adaptive(
            onRefresh: () => ref.read(contactsProvider.notifier).refresh(),
            child: ListView(
              children: [
                if (q.isEmpty && !widget.callMode) ...[
                  _ActionTile(
                    icon: Icons.group_add_outlined,
                    title: 'New group',
                    subtitle: 'Chat with several contacts',
                    onTap: () => context.pushReplacement(Routes.newGroup),
                  ),
                  if (PlatformInfo.isCompanion)
                    _ActionTile(
                      icon: Icons.dialpad_rounded,
                      title: 'Message a phone number',
                      subtitle: 'Start a chat with anyone on ChitChat',
                      onTap: _byNumber,
                    )
                  else
                    _ActionTile(
                      icon: Icons.person_add_alt_1_outlined,
                      title: 'New contact',
                      subtitle: 'Save a number to your phone',
                      onTap: _newContact,
                    ),
                  _ActionTile(
                    icon: Icons.link,
                    title: 'Join a group',
                    subtitle: 'Use an invite link',
                    onTap: _joinGroup,
                  ),
                  const Divider(),
                ],
                if (PlatformInfo.isCompanion && onApp.isEmpty && q.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(Gap.xl),
                    child: Text(
                      'Your ChitChat contacts come from your phone. Open ChitChat on your phone once to load them here.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else if (!PlatformInfo.isCompanion && snap.permission != ContactsPermission.granted)
                  _PermissionCard(permanentlyDenied: snap.permission == ContactsPermission.permanentlyDenied),
                if (onApp.isEmpty && snap.permission == ContactsPermission.granted && !(PlatformInfo.isCompanion && q.isEmpty))
                  Padding(
                    padding: const EdgeInsets.all(Gap.xl),
                    child: Text(
                      q.isEmpty ? 'No registered contacts found' : 'No contacts match "$_query"',
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (onApp.isNotEmpty) SectionHeader('On ${brand.appName}'.toUpperCase()),
                for (final c in onApp) _contactTile(c),
                if (invite.isNotEmpty) ...[
                  SectionHeader('Invite to ${brand.appName}'.toUpperCase()),
                  for (final c in invite)
                    ListTile(
                      leading: Avatar(name: c.name, size: 44),
                      title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(prettyPhone(c.phone)),
                      trailing: TextButton(onPressed: () => _invite(c), child: const Text('Invite')),
                    ),
                ],
                Gap.h32,
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _contactTile(AppContact c) {
    final uid = c.uid!;
    return ListTile(
      leading: Avatar(name: c.name, photoPath: c.photoPath, size: 44),
      title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(c.about?.isNotEmpty == true ? c.about! : prettyPhone(c.phone), maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: widget.callMode
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'Voice call', icon: const Icon(Icons.call_outlined), onPressed: () => _call(uid, video: false)),
              IconButton(tooltip: 'Video call', icon: const Icon(Icons.videocam_outlined), onPressed: () => _call(uid, video: true)),
            ])
          : null,
      onTap: widget.callMode ? () => _call(uid, video: false) : () => _openChat(uid),
    );
  }

  Future<void> _openChat(String uid) async {
    final router = GoRouter.of(context);
    final chatId = await runWithProgress(context, () => ref.read(chatRepositoryProvider).openDirectChat(uid), label: 'Opening chat...');
    if (chatId != null && mounted) router.pushReplacement(Routes.chat(chatId));
  }

  Future<void> _call(String uid, {required bool video}) async {
    context.pop();
    await ref.read(callControllerProvider.notifier).startCall(context, uid, video: video);
  }

  /// Web: there is no phone book, so look the number up directly.
  Future<void> _byNumber() async {
    final raw = await promptText(
      context,
      title: 'Message a phone number',
      hint: 'e.g. +27 82 123 4567',
      maxLength: 20,
      confirmLabel: 'Find',
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    final phone = toE164(raw.trim());
    if (phone == null) {
      showSnack(context, 'Enter a valid phone number with its country code.', error: true);
      return;
    }
    final matches = await runWithProgress(
      context,
      () => ref.read(functionsApiProvider).matchContacts([phone]),
      label: 'Looking up the number...',
    );
    if (matches == null || !mounted) return;
    final uid = matches.where((m) => m['phoneNumber'] == phone).map((m) => m['uid'] as String?).firstOrNull;
    if (uid == null) {
      showSnack(context, '${prettyPhone(phone)} is not on ChitChat yet.', error: true);
      return;
    }
    await _openChat(uid);
  }

  Future<void> _newContact() async {
    try {
      await FlutterContacts.native.showCreator();
      await ref.read(contactsProvider.notifier).refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the contacts app.', error: true);
    }
  }

  Future<void> _joinGroup() async {
    final link = await promptText(context, title: 'Join a group', hint: 'Paste the invite link or code', maxLength: 200, confirmLabel: 'Continue');
    if (link == null || link.trim().isEmpty || !mounted) return;
    final code = inviteCodeFrom(link);
    if (code == null) {
      showSnack(context, 'That is not a valid invite link.', error: true);
      return;
    }
    context.pushReplacement(Routes.joinGroup(code));
  }

  Future<void> _invite(AppContact c) async {
    final message = ref.read(brandProvider).inviteMessage;
    final encoded = Uri.encodeComponent(message);
    // iOS Messages reads `&body=`, Android reads `?body=`.
    final uri = Uri.parse(PlatformInfo.isIOS ? 'sms:${c.phone}&body=$encoded' : 'sms:${c.phone}?body=$encoded');
    try {
      if (await launchUrl(uri)) return;
    } catch (_) {}
    try {
      await SharePlus.instance.share(ShareParams(text: message));
    } catch (_) {
      if (mounted) showSnack(context, 'Unable to send invite. Please try again.', error: true);
    }
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: CircleAvatar(radius: 22, backgroundColor: scheme.primary, child: Icon(icon, color: scheme.onPrimary)),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }
}

class _PermissionCard extends ConsumerWidget {
  const _PermissionCard({required this.permanentlyDenied});

  final bool permanentlyDenied;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
        margin: const EdgeInsets.all(Gap.lg),
        child: Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(
            children: [
              const Icon(Icons.contacts_outlined, size: 40),
              Gap.h12,
              Text('Contacts permission required', style: Theme.of(context).textTheme.titleMedium),
              Gap.h8,
              const Text(
                'Allow contacts access to see which of your contacts are on ChitChat. '
                'Phone numbers are sent to ChitChat only to find matches.',
                textAlign: TextAlign.center,
              ),
              Gap.h12,
              FilledButton(
                onPressed: () => permanentlyDenied
                    ? ref.read(contactsRepositoryProvider).openSettings()
                    : ref.read(contactsProvider.notifier).requestAccess(),
                child: Text(permanentlyDenied ? 'Open settings' : 'Grant permission'),
              ),
            ],
          ),
        ),
      );
}
