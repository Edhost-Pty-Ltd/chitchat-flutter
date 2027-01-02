import '../../security/widgets/security_widgets.dart';
import '../../../core/whats_new/whats_new_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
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
import '../../profile/providers/display_name.dart';
import '../widgets/chat_tile.dart';
import '../widgets/ongoing_cards.dart';
import '../widgets/keep_chats_prompt.dart';
import '../widgets/label_editor.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/highlight_text.dart';
import '../../contacts/data/contacts_repository.dart';
import '../widgets/report_sheet.dart';
import 'chat_screen.dart';
import '../../profile/data/profile_repository.dart';
import '../../../core/widgets/app_sheet.dart';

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
  // Smooth reordering: where each row was last time, and a counter per row
  // that changes when it moves (it restarts that row's slide).
  Map<String, int> _lastIndex = const {};
  final Map<String, int> _moves = {};
  /// chatId -> rows it moved the last time it moved (old - new).
  final Map<String, int> _shift = {};
  String _lastView = '';
  void _trackMoves(List<InboxEntry> rows) {
    final view = '${widget.archived}|$_filter|$_labelId|$_query';
    if (view == _lastView) {
      for (var i = 0; i < rows.length; i++) {
        final id = rows[i].chatId;
        final old = _lastIndex[id];
        if (old != null && old != i) {
          _shift[id] = (old - i).clamp(-12, 12);
          _moves[id] = (_moves[id] ?? 0) + 1;
        }
      }
    } else {
      _shift.clear();
    }
    _lastView = view;
    _lastIndex = {for (var i = 0; i < rows.length; i++) rows[i].chatId: i};
  }

  @override
  void initState() {
    super.initState();
    // Messages go after 72 hours: offer to keep them (once per launch).
    // What's new goes first; the keep-chats prompt waits for the next launch.
    if (!widget.archived && !maybeShowWhatsNew(context, ref)) maybeAskToKeepChats(context, ref);
  }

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
              _trackMoves(filtered);
              // Searching: people in the phone book not written to yet (on
              // ChitChat: open a chat; not on it: invite).
              final me = ref.watch(currentUidProvider);
              final book = _query.isEmpty || widget.archived ? null : ref.watch(contactsProvider).value;
              final chatted = {for (final e in all) ?e.otherUid};
              final digits = _query.replaceAll(RegExp(r'[^0-9+]'), '');
              bool hit(AppContact c) => c.name.toLowerCase().contains(_query) || (digits.length >= 3 && c.phone.contains(digits));
              final contactHits = book == null
                  ? const <AppContact>[]
                  : (book.onApp.where((c) => c.uid != me && !chatted.contains(c.uid) && hit(c)).toList()
                    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));
              final inviteHits = book == null || !brand.features.smsInvite
                  ? const <AppContact>[]
                  : (book.toInvite.where(hit).take(40).toList()
                    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));
              final nothing = filtered.isEmpty && contactHits.isEmpty && inviteHits.isEmpty;
              // Only one row stays swiped open at a time.
              return SlidableAutoCloseBehavior(child: CustomScrollView(slivers: [
                SliverToBoxAdapter(
                  child: TopButtonsBar(
                    title: widget.archived ? 'Archived' : 'Chats',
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
                // "New sign-in on iPhone 15. Was this you?" until the owner secures the account.
                                if (!widget.archived && _query.isEmpty) const SliverToBoxAdapter(child: SecurityAlertBanner()),
                // In a call I left, and live trips in my chats: on top, one tap away.
                if (!widget.archived && _query.isEmpty) const SliverToBoxAdapter(child: OngoingCallCard()),
                if (!widget.archived && _query.isEmpty) const SliverToBoxAdapter(child: ActiveTripsSection()),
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
                              // Hold: rename, change who is in it, delete.
                              onLongPress: () => openLabelEditor(context, label: l),
                            ),
                          // New label, with the people in it.
                          if (brand.features.chatLabels) _AddLabelPill(onTap: () => openLabelEditor(context)),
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
                if (nothing)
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
                else ...[
                  if (_query.isNotEmpty && filtered.isNotEmpty && (contactHits.isNotEmpty || inviteHits.isNotEmpty))
                    const SliverToBoxAdapter(child: _SearchHeader('Chats')),
                  SliverList.builder(
                    itemCount: filtered.length,
                    itemBuilder: (ctx, i) {
                      final e = filtered[i];
                      return _SlideIn(
                        key: ValueKey('${e.chatId}#${_moves[e.chatId] ?? 0}'),
                        rows: _shift[e.chatId] ?? 0,
                        child: _SwipeRow(
                        key: ValueKey(e.chatId),
                        entry: e,
                        onRead: () => _run(context, 'read', e),
                        onPin: () => _run(context, 'pin', e),
                        onArchive: () => _run(context, 'archive', e),
                        onMore: () => _sheetActions(context, e),
                        child: Builder(
                          builder: (tileContext) => ChatTile(
                            entry: e,
                            highlight: _query,
                            showDivider: i < filtered.length - 1,
                            onTap: () => wide
                                ? ref.read(selectedChatProvider.notifier).state = e.chatId
                                : context.push(Routes.chat(e.chatId)),
                            onLongPress: () => _sheetActions(context, e, anchor: anchorOf(tileContext)),
                          ),
                        ),
                      ));
                    },
                  ),
                  if (contactHits.isNotEmpty) ...[
                    const SliverToBoxAdapter(child: _SearchHeader('Contacts')),
                    SliverList.builder(
                      itemCount: contactHits.length,
                      itemBuilder: (_, i) => _ContactHit(
                        contact: contactHits[i],
                        query: _query,
                        onTap: () => _openContact(context, contactHits[i].uid!, wide),
                      ),
                    ),
                  ],
                  if (inviteHits.isNotEmpty) ...[
                    SliverToBoxAdapter(child: _SearchHeader('Invite to ${brand.appName}')),
                    SliverList.builder(
                      itemCount: inviteHits.length,
                      itemBuilder: (_, i) => _ContactHit(
                        contact: inviteHits[i],
                        query: _query,
                        onTap: () => _invite(context, inviteHits[i]),
                        invite: true,
                      ),
                    ),
                  ],
                ],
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

  /// A contact found by the search: their chat (made the first time).
  Future<void> _openContact(BuildContext context, String uid, bool wide) async {
    final router = GoRouter.of(context);
    final chatId = await runWithProgress(context, () => ref.read(chatRepositoryProvider).openDirectChat(uid), label: 'Opening chat...');
    if (chatId == null || !mounted) return;
    if (wide) {
      ref.read(selectedChatProvider.notifier).state = chatId;
    } else {
      router.push(Routes.chat(chatId));
    }
  }
  /// Not on ChitChat yet: the invite by SMS (else the share sheet).
  Future<void> _invite(BuildContext context, AppContact c) async {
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
      if (context.mounted) showSnack(context, 'Unable to send invite. Please try again.', error: true);
    }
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
        if (!e.isGroup && e.otherUid != null) ...[
          GlassMenuItem('report', 'Report ${t.title}', icon: Icons.flag_outlined, destructive: true, groupStart: true),
          GlassMenuItem('block', 'Block ${t.title}', icon: Icons.block_rounded),
        ],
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
    if (action == 'report') {
      await showReportSheet(context, ref, reportedId: e.otherUid!, chatId: e.chatId);
      return;
    }
    if (action == 'block') {
      final other = ref.read(userProfileProvider(e.otherUid!)).value;
      if (other == null) return;
      if (await confirm(context, title: 'Block ${ref.read(displayNameProvider(other.uid))}?', message: 'Blocked contacts cannot call you or send you messages.', confirmLabel: 'Block', destructive: true)) {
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
  final result = await showAppSheet<Set<String>>(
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
class _DetailPlaceholder extends ConsumerWidget {
  const _DetailPlaceholder();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF161717) : const Color(0xFFF7F5F3);
    final fg = dark ? const Color(0xFFBDBDBD) : const Color(0xFF54656F);
    final muted = dark ? const Color(0xFF7D7D7D) : const Color(0xFF8696A0);
    return ColoredBox(
      color: bg,
      child: Stack(
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The logo, toned down like WhatsApp's grey mark.
                Opacity(
                  opacity: 0.55,
                  child: ColorFiltered(
                    colorFilter: const ColorFilter.matrix(<double>[
                      0.33, 0.33, 0.33, 0, 0, //
                      0.33, 0.33, 0.33, 0, 0, //
                      0.33, 0.33, 0.33, 0, 0, //
                      0, 0, 0, 1, 0,
                    ]),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.asset(brand.logoAsset, width: 56, height: 56),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  brand.appName,
                  style: TextStyle(color: fg, fontSize: 30, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                FutureBuilder<PackageInfo>(
                  future: PackageInfo.fromPlatform(),
                  builder: (_, snap) => Text(
                    snap.hasData ? 'Version ${snap.data!.version}' : '',
                    style: TextStyle(color: muted, fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 22,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_rounded, size: 12, color: muted),
                const SizedBox(width: 6),
                Text(
                  'Your personal messages stay between you and the people you chat with',
                  style: TextStyle(color: muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// WhatsApp filter chip: grey pill, brand-tinted when selected.
class _FilterPill extends StatelessWidget {
  const _FilterPill({required this.label, required this.selected, required this.onTap, this.onLongPress});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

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
          onLongPress: onLongPress,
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

/// A chat row that changed place animates there instead of jumping: a chat
/// that came up (a new message, a reminder) fades in at its new place as it
/// settles, and the rows it passed slide down one by one.
class _SlideIn extends StatelessWidget {
  const _SlideIn({super.key, required this.rows, required this.child});
  /// > 0: moved up that many rows; < 0: moved down.
  final int rows;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final up = rows > 0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: rows == 0 ? 0 : 1, end: 0),
      duration: Duration(milliseconds: up ? 380 : 300),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => up
          ? Opacity(
              opacity: (1 - v).clamp(0.0, 1.0),
              child: FractionalTranslation(translation: Offset(0, -0.35 * v), child: c),
            )
          : FractionalTranslation(translation: Offset(0, rows * v), child: c),
      child: child,
    );
  }
}

/// "+" at the end of All / Unread / Groups: a new label.
class _AddLabelPill extends StatelessWidget {
  const _AddLabelPill({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: 'New label',
      child: Material(
        color: dark ? const Color(0xFF1F2633) : const Color(0xFFF0F2F5),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: Icon(Icons.add_rounded, size: 20, color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class _SearchHeader extends StatelessWidget {
  const _SearchHeader(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
        child: Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

/// A phone-book contact in the search results, the match in bold.
class _ContactHit extends StatelessWidget {
  const _ContactHit({required this.contact, required this.query, required this.onTap, this.invite = false});
  final AppContact contact;
  final String query;
  final VoidCallback onTap;
  final bool invite;
  @override
  Widget build(BuildContext context) {
    final c = contact;
    final scheme = Theme.of(context).colorScheme;
    final digits = query.replaceAll(RegExp(r'[^0-9+]'), '');
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: Avatar(name: c.name, photoPath: c.photoPath, size: 50),
      title: HighlightText(c.name, query: query, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500)),
      subtitle: c.phone.contains(digits) && digits.length >= 3
          ? HighlightText(c.phone, query: digits, style: TextStyle(color: scheme.onSurfaceVariant))
          : Text(c.about?.isNotEmpty == true && !invite ? c.about! : prettyPhone(c.phone),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant)),
      trailing: invite ? TextButton(onPressed: onTap, child: const Text('Invite')) : null,
      onTap: onTap,
    );
  }
}
