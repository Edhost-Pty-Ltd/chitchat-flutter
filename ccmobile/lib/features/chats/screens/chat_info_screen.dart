import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/widgets/profile_photo_viewer.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/invite_links.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../contacts/widgets/contact_picker.dart';
import '../../profile/providers/display_name.dart';
import '../../profile/data/profile_repository.dart';
import '../data/chat_repository.dart';
import '../data/presence_service.dart';
import '../domain/chat_models.dart';
import '../providers/chat_providers.dart';
import '../widgets/disappearing_sheet.dart';
import '../widgets/report_sheet.dart';
import 'chats_screen.dart' show pickMuteDuration;

/// Group info (RN ContactProfileScreen isGroup + GroupAdminSections).
class ChatInfoScreen extends ConsumerWidget {
  const ChatInfoScreen({super.key, required this.chatId});

  final String chatId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(chatInfoProvider(chatId));
    return Scaffold(
      appBar: AppBar(title: const Text('Group info')),
      body: AsyncValueView(
        value: info,
        onRetry: () => ref.invalidate(chatInfoProvider(chatId)),
        isEmpty: (i) => i == null,
        empty: const EmptyState(
          icon: Icons.group_off_outlined,
          title: 'You are no longer in this group',
        ),
        data: (i) => _GroupInfoBody(info: i!),
      ),
    );
  }
}

class _GroupInfoBody extends ConsumerWidget {
  const _GroupInfoBody({required this.info});

  final ChatInfo info;

  bool _canEditInfo(String me) =>
      info.isAdmin(me) || !info.onlyAdminsCanEditInfo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider)!;
    final isAdmin = info.isAdmin(me);
    final inbox = ref.watch(inboxEntryProvider(info.id)).value;
    final name = info.groupName ?? 'Group';
    final theme = Theme.of(context);
    // Admins first, then by name.
    final members = [...info.members]
      ..sort((a, b) {
        final ad = (info.isAdmin(b) ? 1 : 0) - (info.isAdmin(a) ? 1 : 0);
        if (ad != 0) return ad;
        return ref
            .read(displayNameProvider(a))
            .toLowerCase()
            .compareTo(ref.read(displayNameProvider(b)).toLowerCase());
      });

    return ContentWidth(
      child: ListView(
        children: [
          Gap.h24,
          Center(
            child: Stack(
              children: [
                GestureDetector(
                  onTap: () => showProfilePhoto(
                    context,
                    photoPath: info.groupPhotoPath,
                    name: name,
                    heroTag: 'group-${info.id}',
                  ),
                  child: Avatar(
                    name: name,
                    photoPath: info.groupPhotoPath,
                    size: 104,
                    isGroup: true,
                    heroTag: 'group-${info.id}',
                  ),
                ),
                if (_canEditInfo(me))
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: IconButton.filled(
                      tooltip: 'Change group photo',
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      onPressed: () => _changePhoto(context, ref),
                    ),
                  ),
              ],
            ),
          ),
          Gap.h12,
          InkWell(
            onTap: _canEditInfo(me) ? () => _rename(context, ref) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.lg,
                vertical: Gap.xs,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      name,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  if (_canEditInfo(me)) ...[
                    Gap.w8,
                    const Icon(Icons.edit_outlined, size: 18),
                  ],
                ],
              ),
            ),
          ),
          Text(
            'Group · ${info.members.length} member${info.members.length == 1 ? '' : 's'}',
            textAlign: TextAlign.center,
          ),
          Gap.h16,
          // Description.
          if (info.description.isNotEmpty || _canEditInfo(me)) ...[
            const SectionHeader('DESCRIPTION'),
            ListTile(
              title: Text(
                info.description.isEmpty
                    ? 'Add a group description'
                    : info.description,
                style: info.description.isEmpty
                    ? TextStyle(color: theme.colorScheme.onSurfaceVariant)
                    : null,
              ),
              trailing: _canEditInfo(me)
                  ? Text(
                      info.description.isEmpty ? 'Add' : 'Edit',
                      style: TextStyle(color: theme.colorScheme.primary),
                    )
                  : null,
              onTap: _canEditInfo(me)
                  ? () => _editDescription(context, ref)
                  : null,
            ),
          ],
          // Media and notifications.
          const Divider(),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Media, links and docs'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.chatMedia(info.id)),
          ),
          ListTile(
            leading: const Icon(Icons.star_outline_rounded),
            title: const Text('Starred messages'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.starredIn(info.id)),
          ),
          ListTile(
            leading: const Icon(Icons.upload_file_outlined),
            title: const Text('Import messages'),
            subtitle: const Text('From WhatsApp text export'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.chatImport(info.id)),
          ),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Chat theme'),
            subtitle: const Text('Bubble colours and corners'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.chatTheme(info.id)),
          ),
          ListTile(
            leading: const Icon(Icons.wallpaper_rounded),
            title: const Text('Background'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.chatBackground(info.id)),
          ),
          ListTile(
            leading: const Icon(Icons.music_note_outlined),
            title: const Text('Notification sound'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.chatSound(info.id)),
          ),
          DisappearingTile(info: info, me: me),
          if (inbox != null)
            ListTile(
              leading: Icon(
                inbox.isMuted
                    ? Icons.notifications_off_outlined
                    : Icons.notifications_outlined,
              ),
              title: const Text('Notifications'),
              subtitle: Text(inbox.isMuted ? 'Muted' : 'On'),
              onTap: () => _toggleMute(context, ref, inbox),
            ),
          // Invite link.
          const SectionHeader('INVITE LINK'),
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: const Text('Share invite link'),
            onTap: () => _shareInvite(context, ref),
          ),
          if (isAdmin)
            ListTile(
              leading: const Icon(Icons.refresh, color: AppColors.danger),
              title: const Text(
                'Reset invite link',
                style: TextStyle(color: AppColors.danger),
              ),
              onTap: () => _resetInvite(context, ref),
            ),
          // Admin settings.
          if (isAdmin) ...[
            const SectionHeader('GROUP SETTINGS'),
            SwitchListTile.adaptive(
              secondary: const Icon(Icons.campaign_outlined),
              title: const Text('Only admins can send messages'),
              value: info.onlyAdminsCanSend,
              onChanged: (v) =>
                  _updateSettings(context, ref, {'onlyAdminsCanSend': v}),
            ),
            SwitchListTile.adaptive(
              secondary: const Icon(Icons.edit_note_outlined),
              title: const Text('Only admins can edit group info'),
              value: info.onlyAdminsCanEditInfo,
              onChanged: (v) =>
                  _updateSettings(context, ref, {'onlyAdminsCanEditInfo': v}),
            ),
          ],
          // Members.
          SectionHeader(
            'PARTICIPANTS (${info.members.length})',
            trailing: isAdmin
                ? TextButton.icon(
                    onPressed: () => _addMembers(context, ref),
                    icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                    label: const Text('Add'),
                  )
                : null,
          ),
          for (final uid in members) _MemberTile(info: info, uid: uid, me: me),
          const Divider(),
          if (info.createdBy != null && info.createdBy != me)
            ListTile(
              leading: const Icon(Icons.flag_outlined, color: AppColors.danger),
              title: const Text(
                'Report group',
                style: TextStyle(color: AppColors.danger),
              ),
              onTap: () => showReportSheet(
                context,
                ref,
                reportedId: info.createdBy!,
                chatId: info.id,
              ),
            ),
          ListTile(
            leading: const Icon(Icons.logout, color: AppColors.danger),
            title: const Text(
              'Leave group',
              style: TextStyle(color: AppColors.danger),
            ),
            onTap: () => _leave(context, ref),
          ),
          Gap.h32,
        ],
      ),
    );
  }

  Future<void> _update(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> patch,
  ) async {
    final refused = await runWithProgress(
      context,
      () => ref.read(functionsApiProvider).updateGroup(info.id, patch),
    );
    if (refused != null && refused.isNotEmpty && context.mounted) {
      showSnack(
        context,
        '${refused.length} contact(s) could not be added because of their privacy settings.',
      );
    }
  }

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final name = await promptText(
      context,
      title: 'Group name',
      initial: info.groupName,
      maxLength: 100,
    );
    if (name == null ||
        name.trim().isEmpty ||
        name.trim() == info.groupName ||
        !context.mounted) {
      return;
    }
    await _update(context, ref, {'name': name.trim()});
  }

  Future<void> _editDescription(BuildContext context, WidgetRef ref) async {
    final text = await promptText(
      context,
      title: 'Group description',
      initial: info.description,
      hint: 'Add a group description',
      maxLength: 500,
    );
    if (text == null || text.trim() == info.description || !context.mounted) {
      return;
    }
    await _update(context, ref, {'description': text.trim()});
  }

  Future<void> _changePhoto(BuildContext context, WidgetRef ref) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      imageQuality: 90,
    );
    if (picked == null || !context.mounted) return;
    await runWithProgress(context, () async {
      final path = await ref
          .read(chatRepositoryProvider)
          .uploadGroupPhoto(info.id, File(picked.path));
      await ref.read(functionsApiProvider).updateGroup(info.id, {
        'photoPath': path,
      });
    }, label: 'Uploading...');
  }

  Future<void> _updateSettings(
    BuildContext context,
    WidgetRef ref,
    Map<String, bool> settings,
  ) => _update(context, ref, {'settings': settings});

  Future<void> _addMembers(BuildContext context, WidgetRef ref) async {
    final current = info.members.toSet();
    final picked = await pickContacts(
      context,
      title: 'Add participants',
      disabled: {for (final uid in current) uid: 'Already in the group'},
      doneLabel: 'Add',
    );
    final add = picked?.where((u) => !current.contains(u)).toList() ?? const [];
    if (add.isEmpty || !context.mounted) return;
    await _update(context, ref, {'addMembers': add});
  }

  Future<void> _toggleMute(
    BuildContext context,
    WidgetRef ref,
    InboxEntry inbox,
  ) async {
    final uid = ref.read(currentUidProvider)!;
    final repo = ref.read(chatRepositoryProvider);
    if (inbox.isMuted) return repo.setMuted(uid, info.id, null);
    final d = await pickMuteDuration(context);
    if (d != null) await repo.setMuted(uid, info.id, d);
  }

  Future<void> _shareInvite(BuildContext context, WidgetRef ref) async {
    final code = await runWithProgress(
      context,
      () => ref.read(functionsApiProvider).getInviteCode(info.id),
    );
    if (code == null) return;
    await SharePlus.instance.share(
      ShareParams(text: inviteShareMessage(info.groupName, code)),
    );
  }

  Future<void> _resetInvite(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Reset invite link?',
      message:
          'The old link stops working. People already in the group stay in it.',
      confirmLabel: 'Reset',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final code = await runWithProgress(
      context,
      () => ref.read(functionsApiProvider).resetInviteCode(info.id),
    );
    if (code != null && context.mounted) {
      showSnack(
        context,
        'Link reset. Share the group again to get the new link.',
      );
    }
  }

  Future<void> _leave(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Leave group?',
      message: 'You will no longer receive messages from this group.',
      confirmLabel: 'Leave group',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final router = GoRouter.of(context);
    final done = await runWithProgress(context, () async {
      await ref.read(chatRepositoryProvider).leaveGroup(info.id);
      return true;
    });
    if (done == true) router.go(Routes.chats);
  }
}

class _MemberTile extends ConsumerWidget {
  const _MemberTile({required this.info, required this.uid, required this.me});

  final ChatInfo info;
  final String uid;
  final String me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider(uid));
    final profile = ref.watch(userProfileProvider(uid)).value;
    final presence = ref.watch(presenceProvider(uid)).value ?? Presence.unknown;
    final isMe = uid == me;
    final memberIsAdmin = info.isAdmin(uid);
    final iAmAdmin = info.isAdmin(me);
    return ListTile(
      leading: Avatar(
        name: name,
        photoPath: profile?.photoPath,
        size: 42,
        online: presence.online && !isMe,
      ),
      title: Text(
        isMe
            ? 'You'
            : (name.isEmpty ? prettyPhone(profile?.phoneNumber) : name),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        isMe
            ? (profile?.about ?? '')
            : (presence.online ? 'Online' : (profile?.about ?? '')),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: memberIsAdmin
          ? Chip(
              label: const Text('Admin'),
              visualDensity: VisualDensity.compact,
              labelStyle: Theme.of(context).textTheme.labelSmall,
            )
          : null,
      onTap: isMe
          ? null
          : () => _actions(context, ref, name, memberIsAdmin, iAmAdmin),
    );
  }

  Future<void> _actions(
    BuildContext context,
    WidgetRef ref,
    String name,
    bool memberIsAdmin,
    bool iAmAdmin,
  ) async {
    final choice = await showChoiceSheet<String>(
      context,
      title: name,
      choices: [
        Choice('message', 'Message $name', icon: Icons.chat_outlined),
        Choice('view', 'View $name', icon: Icons.person_outline),
        if (iAmAdmin)
          Choice(
            'role',
            memberIsAdmin ? 'Remove as admin' : 'Make group admin',
            icon: memberIsAdmin
                ? Icons.remove_moderator_outlined
                : Icons.add_moderator_outlined,
          ),
        if (iAmAdmin)
          Choice(
            'remove',
            'Remove $name',
            icon: Icons.person_remove_outlined,
            destructive: true,
          ),
      ],
    );
    if (!context.mounted) return;
    final api = ref.read(functionsApiProvider);
    switch (choice) {
      case 'message':
        final router = GoRouter.of(context);
        final chatId = await runWithProgress(
          context,
          () => ref.read(chatRepositoryProvider).openDirectChat(uid),
        );
        if (chatId != null) router.push(Routes.chat(chatId));
      case 'view':
        context.push(Routes.user(uid));
      case 'role':
        final ok = await confirm(
          context,
          title: memberIsAdmin
              ? 'Remove $name as admin?'
              : 'Make $name an admin?',
          message: memberIsAdmin
              ? 'They stay in the group but can no longer manage it.'
              : 'Admins can edit the group and manage members.',
          confirmLabel: memberIsAdmin ? 'Remove admin' : 'Make admin',
        );
        if (ok && context.mounted) {
          await runWithProgress(
            context,
            () => api.setMemberRole(
              info.id,
              uid,
              memberIsAdmin ? 'member' : 'admin',
            ),
          );
        }
      case 'remove':
        final ok = await confirm(
          context,
          title: 'Remove $name from the group?',
          confirmLabel: 'Remove',
          destructive: true,
        );
        if (ok && context.mounted) {
          await runWithProgress(
            context,
            () => api.updateGroup(info.id, {
              'removeMembers': [uid],
            }),
          );
        }
    }
  }
}
