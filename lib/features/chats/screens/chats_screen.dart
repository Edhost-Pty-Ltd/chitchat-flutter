import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/utils/invite_links.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/ios_chrome.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../status/screens/updates_screen.dart' show pickStatusMedia;
import '../../../core/widgets/state_views.dart';
import '../../business/data/business_repository.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';
import '../providers/chat_providers.dart';
import '../widgets/chat_peek.dart';
import '../widgets/chat_tile.dart';
import 'chat_screen.dart';
import '../../profile/data/profile_repository.dart';

enum _Filter { all, unread, groups }

class ChatsScreen extends ConsumerStatefulWidget {
  const ChatsScreen({super.key, this.archived = false});
  final bool archived;
  @override
  ConsumerState<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends ConsumerState<ChatsScreen> {
  _Filter _filter = _Filter.all;
  String? _labelId;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final inbox = ref.watch(inboxProvider);
    final labels = brand.features.chatLabels ? (ref.watch(chatLabelsProvider).value ?? const []) : const <ChatLabel>[];

    final dark = Theme.of(context).brightness == Brightness.dark;
    final wide = ResponsiveLayout.showsSplit(context);
    final listPane = Scaffold(
      backgroundColor: dark ? Theme.of(context).scaffoldBackgroundColor : Colors.white,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Expanded(child: AsyncValueView(
          value: inbox,
          onRetry: () => ref.invalidate(inboxProvider),
          data: (all) {
            final archivedCount = all.where((e) => e.archived).length;
            var list = all.where((e) => e.archived == widget.archived).toList();
            list = switch (_filter) {
              _Filter.all => list,
              _Filter.unread => list.where((e) => e.unreadCount > 0).toList(),
              _Filter.groups => list.where((e) => e.isGroup).toList(),
            };
            if (_labelId != null) {
              final label = labels.where((l) => l.id == _labelId).firstOrNull;
              list = list.where((e) => label?.chatIds.contains(e.chatId) ?? false).toList();
            }
            // Pinned chats first, like WhatsApp; the inbox is already newest first.
            list = [...list.where((e) => e.pinned), ...list.where((e) => !e.pinned)];
            return Consumer(builder: (context, ref, _) {
              final filtered = _query.isEmpty
                  ? list
                  : list
                      .where((e) =>
                          chatTitle(ref, e).title.toLowerCase().contains(_query) ||
                          (e.lastMessage?.text.toLowerCase().contains(_query) ?? false))
                      .toList();
              // Only one row stays swiped open at a time.
              return SlidableAutoCloseBehavior(child: CustomScrollView(slivers: [
                SliverToBoxAdapter(
                  child: TopButtonsBar(
                    leading: [
                      if (widget.archived)
                        RoundIconButton(icon: Icons.chevron_left_rounded, tooltip: 'Back', onPressed: () => context.pop())
                      else
                        RoundIconButton(icon: Icons.more_horiz_rounded, tooltip: 'More', onPressed: () => _more(context)),
                    ],
                    trailing: [
                      if (!widget.archived && brand.features.status)
                        RoundIconButton(
                          icon: Icons.photo_camera_outlined,
                          tooltip: 'Camera',
                          onPressed: () => pickStatusMedia(context, ImageSource.camera),
                        ),
                      if (!widget.archived)
                        RoundIconButton(
                          icon: Icons.add_rounded,
                          tooltip: 'New chat',
                          filled: true,
                          onPressed: () => context.push(Routes.newChat),
                        ),
                    ],
                  ),
                ),
                SliverToBoxAdapter(child: LargeTitle(widget.archived ? 'Archived' : 'Chats')),
                SliverToBoxAdapter(
                  child: SearchPill(
                    hint: 'Search',
                    onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                  ),
                ),
                if (!widget.archived && _query.isEmpty)
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                        children: [
                          for (final f in _Filter.values)
                            _FilterPill(
                              label: switch (f) { _Filter.all => 'All', _Filter.unread => 'Unread', _Filter.groups => 'Groups' },
                              selected: _filter == f && _labelId == null,
                              onTap: () => setState(() {
                                _filter = f;
                                _labelId = null;
                              }),
                            ),
                          for (final l in labels)
                            _FilterPill(
                              label: l.title,
                              selected: _labelId == l.id,
                              onTap: () => setState(() {
                                _labelId = _labelId == l.id ? null : l.id;
                                _filter = _Filter.all;
                              }),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (!widget.archived && archivedCount > 0 && _query.isEmpty)
                  SliverToBoxAdapter(
                    child: InkWell(
                      onTap: () => context.push(Routes.archived),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(28, 12, 20, 12),
                        child: Row(children: [
                          Icon(Icons.inventory_2_outlined, size: 22, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          const SizedBox(width: 30),
                          const Expanded(child: Text('Archived', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600))),
                          Text('$archivedCount', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        ]),
                      ),
                    ),
                  ),
                if (filtered.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: widget.archived ? Icons.inventory_2_outlined : Icons.chat_bubble_outline_rounded,
                      title: _query.isNotEmpty
                          ? 'No chats match "$_query"'
                          : widget.archived
                              ? 'No archived chats'
                              : _filter == _Filter.unread
                                  ? 'You are all caught up'
                                  : 'No chats yet',
                      message: _query.isEmpty && !widget.archived && _filter == _Filter.all && _labelId == null
                          ? 'Start a conversation with someone in your contacts.'
                          : null,
                      action: _query.isEmpty && !widget.archived && _filter == _Filter.all ? () => context.push(Routes.newChat) : null,
                      actionLabel: 'Start a chat',
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: filtered.length,
                    itemBuilder: (ctx, i) {
                      final e = filtered[i];
                      return _SwipeRow(
                        key: ValueKey(e.chatId),
                        entry: e,
                        onRead: () => _run(context, 'read', e),
                        onPin: () => _run(context, 'pin', e),
                        onArchive: () => _run(context, 'archive', e),
                        onMore: () => _sheetActions(context, e),
                        child: Builder(
                          builder: (tileContext) => ChatTile(
                            entry: e,
                            showDivider: i < filtered.length - 1,
                            onTap: () => wide
                                ? ref.read(selectedChatProvider.notifier).state = e.chatId
                                : context.push(Routes.chat(e.chatId)),
                            onLongPress: () => _sheetActions(context, e, anchor: anchorOf(tileContext)),
                          ),
                        ),
                      );
                    },
                  ),
                tabBarClearance,
              ]));
            });
          },
        )),
        ]),
      ),
    );

    // Wide (tablet/desktop): master-detail, WhatsApp Web style.
    if (!widget.archived && wide) {
      final selected = ref.watch(selectedChatProvider);
      return Scaffold(
        body: Row(children: [
          SizedBox(width: ResponsiveLayout.listPanelWidth, child: listPane),
          const VerticalDivider(width: 1),
          Expanded(
            child: selected == null
                ? const _DetailPlaceholder()
                : ChatScreen(chatId: selected, embedded: true),
          ),
        ]),
      );
    }
    return listPane;
  }

  /// "…" menu (WhatsApp: top-left on iOS).
  Future<void> _more(BuildContext context) async {
    final brand = ref.read(brandProvider);
    final uid = ref.read(currentUidProvider);
    final v = await showChoiceSheet<String>(
      context,
      choices: [
        const Choice('group', 'New group', icon: Icons.group_add_outlined),
        const Choice('read', 'Read all', icon: Icons.done_all_rounded),
        if (brand.features.broadcast) const Choice('broadcast', 'Broadcast lists', icon: Icons.campaign_outlined),
        if (brand.features.chatLabels) const Choice('labels', 'Manage labels', icon: Icons.label_outline),
        const Choice('join', 'Join a group with a link', icon: Icons.link_rounded),
      ],
    );
    if (!context.mounted || v == null) return;
    switch (v) {
      case 'group':
        context.push(Routes.newGroup);
      case 'broadcast':
        context.push(Routes.broadcasts);
      case 'labels':
        context.push(Routes.labels);
      case 'join':
        await _joinByCode(context);
      case 'read':
        final inbox = ref.read(inboxProvider).value ?? const [];
        final repo = ref.read(chatRepositoryProvider);
        if (uid == null) return;
        await runWithProgress(context, () async {
          for (final e in inbox.where((e) => e.unreadCount > 0)) {
            await repo.markChatRead(uid, e.chatId);
          }
        }, label: 'Marking as read…');
    }
  }

  Future<void> _joinByCode(BuildContext context) async {
    final value = await promptText(context, title: 'Join a group', hint: 'Paste the invite link or code', maxLength: 200, confirmLabel: 'Continue');
    if (value == null || value.isEmpty || !context.mounted) return;
    final code = inviteCodeFrom(value);
    if (code == null) {
      showSnack(context, 'That is not a valid invite link.', error: true);
      return;
    }
    context.push(Routes.joinGroup(code));
  }

  /// Long-press / swipe "More": a peek of the chat with the glass action
  /// menu under it (WhatsApp iOS). Block and Delete confirm inside [_run].
  Future<void> _sheetActions(BuildContext context, InboxEntry e, {Rect? anchor}) async {
    final brand = ref.read(brandProvider);
    final t = chatTitle(ref, e);
    final size = chatPeekSize(context);
    final screen = MediaQuery.sizeOf(context);
    final at = anchor ??
        Rect.fromCenter(center: Offset(screen.width / 2, screen.height / 2), width: size.width, height: 60);
    final action = await showGlassMenu<String>(
      context,
      anchor: Rect.fromLTWH(16, at.top, screen.width - 32, at.height),
      preview: ChatPeekPreview(entry: e, size: size),
      previewSize: size,
      items: [
        if (e.unreadCount > 0) const GlassMenuItem('read', 'Mark as read', icon: Icons.mark_chat_read_outlined),
        GlassMenuItem('archive', e.archived ? 'Unarchive' : 'Archive', icon: Icons.inventory_2_outlined),
        GlassMenuItem('mute', e.isMuted ? 'Unmute' : 'Mute', icon: e.isMuted ? Icons.notifications_none_rounded : Icons.notifications_off_outlined),
        GlassMenuItem('pin', e.pinned ? 'Unpin' : 'Pin', icon: e.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded),
        GlassMenuItem('info', e.isGroup ? 'Group info' : 'Contact info', icon: Icons.info_outline_rounded),
        if (brand.features.chatLabels) const GlassMenuItem('label', 'Change list', icon: Icons.label_outline_rounded),
        const GlassMenuItem('clear', 'Clear chat', icon: Icons.cancel_outlined),
        if (!e.isGroup && e.otherUid != null)
          GlassMenuItem('block', 'Block ${t.title}', icon: Icons.block_rounded, groupStart: true),
        if (e.isGroup && !e.removed)
          GlassMenuItem('leave', 'Exit group', icon: Icons.logout_rounded, destructive: true, groupStart: e.isGroup)
        else
          GlassMenuItem('delete', 'Delete chat', icon: Icons.delete_outline_rounded, destructive: true, groupStart: e.isGroup || e.otherUid == null),
      ],
    );
    if (action != null && context.mounted) await _run(context, action, e);
  }

  Future<void> _run(BuildContext context, String action, InboxEntry e) async {
    final uid = ref.read(currentUidProvider)!;
    final repo = ref.read(chatRepositoryProvider);
    if (action == 'info') {
      context.push(e.isGroup ? Routes.chatInfo(e.chatId) : Routes.user(e.otherUid!));
      return;
    }
    if (action == 'block') {
      final other = ref.read(userProfileProvider(e.otherUid!)).value;
      if (other == null) return;
      if (await confirm(context, title: 'Block ${other.bestName}?', message: 'Blocked contacts cannot call you or send you messages.', confirmLabel: 'Block', destructive: true)) {
        await ref.read(profileRepositoryProvider).block(uid, other);
      }
      return;
    }
    if (!context.mounted) return;
    try {
      switch (action) {
        case 'pin':
          await repo.setPinned(uid, e.chatId, !e.pinned);
        case 'mute':
          if (e.isMuted) {
            await repo.setMuted(uid, e.chatId, null);
          } else {
            final d = await pickMuteDuration(context);
            if (d != null) await repo.setMuted(uid, e.chatId, d);
          }
        case 'archive':
          await repo.setArchived(uid, e.chatId, !e.archived);
        case 'read':
          await repo.markChatRead(uid, e.chatId);
        case 'label':
          await showLabelPicker(context, ref, e);
        case 'clear':
          if (await confirm(context, title: 'Clear this chat?', message: 'Messages are removed from this device and your account. Others keep their copy.', confirmLabel: 'Clear', destructive: true)) {
            await repo.clearChat(uid, e.chatId);
          }
        case 'delete':
          if (await confirm(context, title: 'Delete this chat?', message: 'The chat and its history are removed for you only.', confirmLabel: 'Delete', destructive: true)) {
            await repo.deleteChat(uid, e.chatId);
          }
        case 'leave':
          if (await confirm(context, title: 'Exit "${e.title ?? 'group'}"?', confirmLabel: 'Exit', destructive: true)) {
            await repo.leaveGroup(e.chatId);
          }
      }
    } catch (err) {
      if (context.mounted) showError(context, err);
    }
  }
}

Future<Duration?> pickMuteDuration(BuildContext context) => showChoiceSheet<Duration>(
      context,
      title: 'Mute notifications for…',
      choices: const [
        Choice(Duration(hours: 8), '8 hours'),
        Choice(Duration(days: 7), '1 week'),
        Choice(Duration(days: 365 * 50), 'Always'),
      ],
    );

/// Business: put a chat under one or more labels.
Future<void> showLabelPicker(BuildContext context, WidgetRef ref, InboxEntry e) async {
  final labels = ref.read(chatLabelsProvider).value ?? const [];
  if (labels.isEmpty) {
    showSnack(context, 'Create a label first in Manage labels.');
    return;
  }
  final selected = {for (final l in labels) if (l.chatIds.contains(e.chatId)) l.id};
  final result = await showModalBottomSheet<Set<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final l in labels)
            CheckboxListTile.adaptive(
              value: selected.contains(l.id),
              title: Text(l.title),
              onChanged: (v) => setState(() => v == true ? selected.add(l.id) : selected.remove(l.id)),
            ),
          Padding(
            padding: const EdgeInsets.all(Gap.lg),
            child: FilledButton(onPressed: () => Navigator.pop(ctx, selected), child: const Text('Save')),
          ),
        ]),
      ),
    ),
  );
  if (result == null) return;
  final repo = ref.read(businessRepositoryProvider);
  final uid = ref.read(currentUidProvider)!;
  for (final l in labels) {
    final has = l.chatIds.contains(e.chatId);
    final want = result.contains(l.id);
    if (has != want) await repo.toggleChatInLabel(uid, l, e.chatId, want);
  }
}


/// Placeholder in the wide layout's detail pane before a chat is picked.
class _DetailPlaceholder extends StatelessWidget {
  const _DetailPlaceholder();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.forum_outlined,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 12),
            Text(
              'Pick a chat to read it here',
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// WhatsApp filter chip: grey pill, brand-tinted when selected.
class _FilterPill extends StatelessWidget {
  const _FilterPill({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected ? scheme.primary.withValues(alpha: dark ? 0.35 : 0.12) : (dark ? const Color(0xFF1F2633) : const Color(0xFFF0F2F5)),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: selected ? (dark ? Colors.white : scheme.primary) : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Chat row with WhatsApp swipe actions: right shows Read and Pin, left
/// shows More and Archive. A full swipe left archives.
class _SwipeRow extends StatelessWidget {
  const _SwipeRow({
    super.key,
    required this.entry,
    required this.child,
    required this.onRead,
    required this.onPin,
    required this.onArchive,
    required this.onMore,
  });
  final InboxEntry entry;
  final Widget child;
  final VoidCallback onRead;
  final VoidCallback onPin;
  final VoidCallback onArchive;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    const grey = Color(0xFF8E8E93);
    SlidableAction action(IconData icon, String label, Color bg, VoidCallback onTap) => SlidableAction(
          onPressed: (_) => onTap(),
          backgroundColor: bg,
          foregroundColor: Colors.white,
          icon: icon,
          label: label,
          padding: EdgeInsets.zero,
        );
    return Slidable(
      groupTag: 'inbox',
      startActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: entry.unreadCount > 0 ? 0.42 : 0.22,
        children: [
          if (entry.unreadCount > 0) action(Icons.mark_chat_read_outlined, 'Read', brand, onRead),
          action(entry.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded, entry.pinned ? 'Unpin' : 'Pin', grey, onPin),
        ],
      ),
      endActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.42,
        dismissible: DismissiblePane(onDismissed: onArchive, closeOnCancel: true, confirmDismiss: () async => true),
        children: [
          action(Icons.more_horiz_rounded, 'More', grey, onMore),
          action(Icons.inventory_2_outlined, entry.archived ? 'Unarchive' : 'Archive', brand, onArchive),
        ],
      ),
      child: child,
    );
  }
}

/// "Connecting..." while the phone has a network but Firebase is not
/// reachable, "Waiting for connection" with no network, nothing when online.
