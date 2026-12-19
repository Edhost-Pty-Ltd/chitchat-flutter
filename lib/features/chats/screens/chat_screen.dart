import 'dart:async';

import 'package:chat_bubbles/chat_bubbles.dart' show DateChip, TypingIndicator;
import 'package:flutter/services.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../status/widgets/status_avatar.dart';
import '../../../app/brand_config.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../calls/providers/call_controller.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/domain/user_profile.dart';
import '../../profile/providers/display_name.dart';
import '../data/chat_repository.dart';
import '../data/presence_service.dart';
import '../../notifications/services/push_service.dart';
import '../domain/chat_models.dart';
import '../providers/chat_providers.dart';
import '../providers/voice_playback.dart';
import '../../../core/widgets/ios_chrome.dart';
import '../widgets/chat_wallpaper.dart';
import '../widgets/composer.dart';
import '../widgets/message_bubble.dart';
import '../widgets/report_sheet.dart';
import 'forward_screen.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.chatId, this.embedded = false});
  final String chatId;

  /// Shown inside the wide layout's detail pane: the back button clears the
  /// selection instead of popping a route.
  final bool embedded;
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  bool _showJump = false;
  String? _highlightId;
  Timer? _readDebounce;
  late final PresenceService _presence = ref.read(presenceServiceProvider);
  late final PushService _push = ref.read(pushServiceProvider);
  // Cached: dispose() must not read providers.
  late final VoicePlaybackController _voice = ref.read(voicePlaybackProvider.notifier);

  /// Presence tells the functions not to push this chat; the push service
  /// skips foreground banners for it.
  void _setActive(bool active) {
    _presence.setActiveChat(active ? widget.chatId : null);
    if (active) {
      _push.activeChatId = widget.chatId;
    } else if (_push.activeChatId == widget.chatId) {
      _push.activeChatId = null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    _setActive(true);
    // Hides the voice-note strip while this chat is on screen.
    _voice.chatOpened(widget.chatId);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _readDebounce?.cancel();
    _setActive(false);
    _voice.chatClosed(widget.chatId);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _setActive(true);
      _scheduleRead();
    } else if (state == AppLifecycleState.paused) {
      _setActive(false);
    }
  }

  void _onScroll() {
    final show = _scroll.hasClients && _scroll.offset > 400;
    if (show != _showJump) setState(() => _showJump = show);
    if (_scroll.hasClients &&
        _scroll.position.pixels > _scroll.position.maxScrollExtent - 300) {
      ref.read(messageWindowProvider(widget.chatId).notifier).loadMore();
    }
  }

  /// Mark visible incoming messages delivered/read and reset my unread count.
  void _scheduleRead() {
    _readDebounce?.cancel();
    // Capture everything needed right now, before the 400 ms delay, so the
    // timer callback never touches ref or context (the widget may be gone by
    // then, causing "looking up a deactivated widget's ancestor").
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    final messages = ref.read(messagesProvider(widget.chatId)).value ?? const [];
    final readReceipts = ref.read(mySettingsProvider).value?.privacy.readReceipts ?? true;
    final repo = ref.read(chatRepositoryProvider);
    final unreadNow = ref.read(inboxEntryProvider(widget.chatId)).value?.unreadCount ?? 0;
    _readDebounce = Timer(const Duration(milliseconds: 400), () async {
      await repo
          .markReceipts(widget.chatId, uid, messages.take(100), read: readReceipts)
          .catchError((_) {});
      if (unreadNow > 0) {
        await repo.markChatRead(uid, widget.chatId).catchError((_) {});
      }
    });
  }

  void _jumpToBottom() => _scroll.animateTo(
    0,
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeOut,
  );

  void _jumpToMessage(String id, List<ChatMessage> messages) {
    final index = messages.indexWhere((m) => m.id == id);
    if (index < 0) {
      showSnack(context, 'That message is no longer available.');
      return;
    }
    // Approximate jump, then highlight.
    _scroll.animateTo(
      (index * 72.0).clamp(0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
    setState(() => _highlightId = id);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlightId = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(currentUidProvider) ?? '';
    final chat = ref.watch(chatInfoProvider(widget.chatId));
    final messages = ref.watch(messagesProvider(widget.chatId));
    final uploads = ref
        .watch(uploadQueueProvider)
        .where((u) => u.chatId == widget.chatId)
        .toList();
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    ref.listen(messagesProvider(widget.chatId), (_, next) {
      if (next.hasValue) _scheduleRead();
    });

    final info = chat.value;
    if (chat.isLoading && info == null) {
      return const Scaffold(body: LoadingView());
    }
    if (info == null) {
      return Scaffold(
        appBar: AppBar(),
        body: chat.hasError
            ? ErrorView(
                error: chat.error!,
                onRetry: () => ref.invalidate(chatInfoProvider(widget.chatId)),
              )
            : const EmptyState(
                icon: Ionicons.chatbubbleOutline,
                title: 'This chat is not available',
                message: 'You may have been removed from it.',
              ),
      );
    }

    final others = info.members.where((m) => m != uid).toList();
    final otherUid = info.isGroup ? null : info.otherMember(uid);
    final activeCall = otherUid == null ? null : ref.watch(activeCallWithProvider(otherUid));
    final blocked =
        otherUid != null && ref.watch(blockedIdsProvider).contains(otherUid);
    final isMember = info.members.contains(uid);
    final canSend =
        isMember && !blocked && (!info.onlyAdminsCanSend || info.isAdmin(uid));

    return Scaffold(
      backgroundColor: dark
          ? AppColors.chatBackgroundDark
          : AppColors.chatBackground,
      appBar: _ChatAppBar(info: info, otherUid: otherUid, embedded: widget.embedded),
      body: Column(
        children: [
          _PinnedBar(
            chatId: widget.chatId,
            onTap: (id) => _jumpToMessage(id, messages.value ?? const []),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ChatWallpaper(tint: theme.colorScheme.primary),
                ),
                AsyncValueView(
                  value: messages,
                  onRetry: () =>
                      ref.invalidate(messagesProvider(widget.chatId)),
                  data: (list) {
                    if (list.isEmpty && uploads.isEmpty && activeCall == null) {
                      return EmptyState(
                        icon: Ionicons.handLeftOutline,
                        title: info.isGroup
                            ? 'Say hello to the group'
                            : 'Say hello',
                        message: 'Messages disappear after 72 hours.',
                      );
                    }
                    // A live call with this contact surfaces as its own call
                    // bubble ("Voice call • In call • Tap to return").
                    final messages = activeCall == null
                        ? list
                        : [
                            ChatMessage(
                              id: 'active_call_${activeCall.callId}',
                              chatId: widget.chatId,
                              senderId: activeCall.isOutgoing ? uid : activeCall.otherUid,
                              type: MessageType.call,
                              call: {
                                'callId': activeCall.callId,
                                'callType': activeCall.isVideo ? 'video' : 'audio',
                                'outcome': 'answered',
                                'durationSec': activeCall.connectedAt == null
                                    ? 0
                                    : DateTime.now().difference(activeCall.connectedAt!).inSeconds,
                              },
                              createdAt: activeCall.connectedAt ?? DateTime.now(),
                            ),
                            ...list,
                          ];
                    final items = _buildItems(messages);
                    return ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.symmetric(vertical: Gap.sm),
                      // +1 for the typing indicator slot at the top (index 0 when reversed)
                      itemCount: items.length + uploads.length + 1,
                      itemBuilder: (ctx, i) {
                        // Typing indicator at the top of the conversation (index 0 in reverse list).
                        if (i == 0) {
                          final typing =
                              ref.watch(typingProvider(widget.chatId)).value ??
                              const {};
                          final showTyping = typing.isNotEmpty;
                          return showTyping
                              ? Padding(
                                  padding: const EdgeInsets.only(
                                    left: 8,
                                    bottom: 4,
                                  ),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: TypingIndicator(
                                      showIndicator: true,
                                      bubbleColor: dark
                                          ? AppColors.bubbleIncomingDark
                                          : AppColors.bubbleIncoming,
                                      dotColor: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink();
                        }
                        final adjustedI = i - 1;
                        if (adjustedI < uploads.length) {
                          return _UploadBubble(
                            upload: uploads[uploads.length - 1 - adjustedI],
                          );
                        }
                        final item = items[adjustedI - uploads.length];
                        if (item is DateTime) {
                          return DateChip(
                            date: item,
                            color: Theme.of(context).colorScheme.surface
                                .withValues(alpha: 0.85),
                          );
                        }
                        final m = item as ChatMessage;
                        // Items are newest first: +1 is older, -1 is newer.
                        final k = adjustedI - uploads.length;
                        bool sameSender(int j) {
                          if (j < 0 || j >= items.length) return false;
                          final o = items[j];
                          return o is ChatMessage && !o.isSystem && o.type != MessageType.call && o.senderId == m.senderId;
                        }
                        return Builder(
                          key: ValueKey(m.id),
                          builder: (bubbleContext) => MessageBubble(
                            message: m,
                            isMine: m.senderId == uid,
                            otherMembers: others,
                            showSender: info.isGroup,
                            firstInRun: !sameSender(k + 1),
                            lastInRun: !sameSender(k - 1),
                            highlighted: _highlightId == m.id,
                            onReplyTap: (id) => _jumpToMessage(id, list),
                            onLongPress: () => _messageActions(
                              context,
                              m,
                              info,
                              anchor: anchorOf(bubbleContext),
                              others: others,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
                if (_showJump)
                  Positioned(
                    right: Gap.lg,
                    bottom: Gap.lg,
                    // WhatsApp's small "jump to latest" chevron, not a FAB.
                    child: RoundIconButton(
                      icon: Ionicons.chevronDown,
                      tooltip: 'Scroll to latest',
                      size: 38,
                      onPressed: _jumpToBottom,
                    ),
                  ),
              ],
            ),
          ),
          if (!isMember)
            const _Notice(
              text: "You can't send messages to this group because you're no longer a participant.",
            )
          else if (blocked)
            _Notice(
              text: 'You blocked this contact.',
              action: 'Unblock',
              onAction: () =>
                  ref.read(profileRepositoryProvider).unblock(uid, otherUid),
            )
          else if (!canSend)
            const _Notice(text: 'Only admins can send messages.')
          else
            Composer(
              chatId: widget.chatId,
              onSent: () {
                if (_scroll.hasClients) _jumpToBottom();
              },
            ),
        ],
      ),
    );
  }

  /// Messages (newest first) interleaved with day separators.
  List<Object> _buildItems(List<ChatMessage> list) {
    final out = <Object>[];
    for (var i = 0; i < list.length; i++) {
      final m = list[i];
      out.add(m);
      final day = _day(m.createdAt ?? DateTime.now());
      final next = i + 1 < list.length
          ? _day(list[i + 1].createdAt ?? DateTime.now())
          : null;
      if (next == null || next != day) out.add(day);
    }
    return out;
  }

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  Future<void> _messageActions(
    BuildContext context,
    ChatMessage m,
    ChatInfo info, {
    Rect? anchor,
    List<String> others = const [],
  }) async {
    final uid = ref.read(currentUidProvider)!;
    final mine = m.senderId == uid;
    if (m.deletedForEveryone) {
      final ok = await confirm(
        context,
        title: 'Delete for me?',
        confirmLabel: 'Delete',
        destructive: true,
      );
      if (ok) {
        await ref
            .read(chatRepositoryProvider)
            .deleteForMe(widget.chatId, m.id, uid);
      }
      return;
    }
    if (m.isSystem || m.type == MessageType.call) return;
    const quick = ['👍', '❤️', '😂', '😮', '😢', '🙏'];
    final at =
        anchor ??
        Rect.fromCenter(
          center: MediaQuery.sizeOf(context).center(Offset.zero),
          width: 200,
          height: 60,
        );
    final dark = Theme.of(context).brightness == Brightness.dark;
    final action = await showGlassMenu<String>(
      context,
      anchor: at,
      // The pressed message, lifted above the blur.
      preview: MessageBubble(
        message: m,
        isMine: mine,
        otherMembers: others,
        showSender: info.isGroup,
        onLongPress: () {},
      ),
      top: Builder(
        builder: (ctx) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: dark ? const Color(0xEE232A36) : Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in quick)
                GestureDetector(
                  onTap: () => Navigator.pop(ctx, 'react:$e'),
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: m.reactions[uid] == e
                          ? Theme.of(ctx).colorScheme.primary
                                .withValues(alpha: 0.18)
                          : null,
                      shape: BoxShape.circle,
                    ),
                    child: Text(e, style: const TextStyle(fontSize: 28)),
                  ),
                ),
              GestureDetector(
                onTap: () => Navigator.pop(ctx, 'react:+'),
                child: Container(
                  margin: const EdgeInsets.only(left: 4),
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.onSurface
                        .withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Ionicons.add, size: 22),
                ),
              ),
            ],
          ),
        ),
      ),
      items: [
        const GlassMenuItem('reply', 'Reply', icon: Ionicons.arrowUndoOutline),
        const GlassMenuItem('forward', 'Forward', icon: Ionicons.arrowRedoOutline),
        if (!m.pending)
          GlassMenuItem(
            'pin',
            m.pinnedAt != null ? 'Unpin' : 'Pin',
            icon: m.pinnedAt != null ? Ionicons.pinOutline : Ionicons.pin,
          ),
        if ((m.text ?? '').isNotEmpty)
          const GlassMenuItem('copy', 'Copy', icon: Ionicons.copyOutline),
        if (mine && m.type == MessageType.text && !m.pending)
          const GlassMenuItem('edit', 'Edit', icon: Ionicons.createOutline),
        if (mine)
          const GlassMenuItem('info', 'Info', icon: Ionicons.informationCircleOutline),
        if (!mine)
          const GlassMenuItem('report', 'Report', icon: Ionicons.flagOutline),
        const GlassMenuItem(
          'delete',
          'Delete',
          icon: Ionicons.trashOutline,
          destructive: true,
        ),
      ],
    );
    if (!context.mounted || action == null) return;
    final repo = ref.read(chatRepositoryProvider);
    try {
      if (action == 'react:+') {
        final picked = await _pickReaction(context);
        if (picked == null) return;
        await repo.react(
          widget.chatId,
          m.id,
          uid,
          m.reactions[uid] == picked ? null : picked,
        );
        return;
      }
      if (action.startsWith('react:')) {
        final emoji = action.substring(6);
        await repo.react(
          widget.chatId,
          m.id,
          uid,
          m.reactions[uid] == emoji ? null : emoji,
        );
        return;
      }
      switch (action) {
        case 'reply':
          ref.read(composerProvider(widget.chatId).notifier).reply(m);
        case 'pin':
          await repo.setMessagePinned(widget.chatId, m.id, uid, m.pinnedAt == null);
          if (context.mounted) showSnack(context, m.pinnedAt == null ? 'Message pinned' : 'Message unpinned');
        case 'copy':
          await Clipboard.setData(ClipboardData(text: m.text ?? ''));
          if (context.mounted) showSnack(context, 'Copied');
        case 'forward':
          final targets = await Navigator.of(context).push<List<String>>(
            MaterialPageRoute(
              builder: (_) => ForwardScreen(excludeChatId: widget.chatId),
            ),
          );
          if (targets != null && targets.isNotEmpty && context.mounted) {
            final n = await runWithProgress(
              context,
              () => repo.forward(m, uid, targets),
              label: 'Forwarding...',
            );
            if (n != null && context.mounted) {
              showSnack(
                context,
                'Forwarded to $n ${n == 1 ? 'chat' : 'chats'}',
              );
            }
          }
        case 'edit':
          ref.read(composerProvider(widget.chatId).notifier).edit(m);
        case 'info':
          _messageInfo(context, m, info);
        case 'report':
          await showReportSheet(
            context,
            ref,
            reportedId: m.senderId,
            chatId: widget.chatId,
            messageId: m.id,
          );
        case 'delete':
          final choice = await showChoiceSheet<String>(
            context,
            title: 'Delete message?',
            choices: [
              const Choice(
                'me',
                'Delete for me',
                icon: Ionicons.trashOutline,
                destructive: true,
              ),
              if (mine && !m.pending)
                const Choice(
                  'everyone',
                  'Delete for everyone',
                  icon: Ionicons.trash,
                  destructive: true,
                ),
            ],
          );
          if (choice == 'me') await repo.deleteForMe(widget.chatId, m.id, uid);
          if (choice == 'everyone') await repo.deleteForEveryone(m);
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<String?> _pickReaction(BuildContext context) =>
      showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: SizedBox(
            height: 340,
            child: EmojiPicker(
              onEmojiSelected: (_, e) => Navigator.pop(ctx, e.emoji),
              config: const Config(
                height: 340,
                bottomActionBarConfig: BottomActionBarConfig(enabled: false),
              ),
            ),
          ),
        ),
      );

  void _messageInfo(BuildContext context, ChatMessage m, ChatInfo info) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final me = ref.watch(currentUidProvider);
          final members = info.members.where((u) => u != me).toList();
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.all(Gap.lg),
                  child: Text(
                    'Message info',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                ),
                for (final u in members)
                  ListTile(
                    title: Text(ref.watch(displayNameProvider(u))),
                    subtitle: Text(
                      m.readBy[u] != null
                          ? 'Read ${chatListStamp(m.readBy[u])} ${timeOfDay(m.readBy[u])}'
                          : m.deliveredTo[u] != null
                          ? 'Delivered ${chatListStamp(m.deliveredTo[u])} ${timeOfDay(m.deliveredTo[u])}'
                          : 'Not delivered yet',
                    ),
                    leading: Icon(
                      m.readBy[u] != null
                          ? Ionicons.checkmarkDone
                          : Ionicons.checkmark,
                      color: m.readBy[u] != null ? AppColors.read : null,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(Gap.lg),
                  child: Text(
                    'Read receipts are hidden for people who turned them off.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ChatAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const _ChatAppBar({required this.info, required this.otherUid, this.embedded = false});
  final ChatInfo info;
  final String? otherUid;
  final bool embedded;

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final uid = ref.watch(currentUidProvider);
    final typing = ref.watch(typingProvider(info.id)).value ?? const {};
    final other = otherUid == null
        ? null
        : ref.watch(userProfileProvider(otherUid!)).value;
    final title = info.isGroup
        ? (info.groupName ?? 'Group')
        : ref.watch(displayNameProvider(otherUid ?? ''));
    final photo = info.isGroup ? info.groupPhotoPath : other?.photoPath;
    final presence = otherUid == null
        ? null
        : ref.watch(presenceProvider(otherUid!)).value;

    String? subtitle;
    if (typing.isNotEmpty) {
      subtitle = info.isGroup
          ? '${typing.map((u) => ref.watch(displayNameProvider(u))).join(', ')} typing...'
          : 'typing...';
    } else if (info.isGroup) {
      // Member names (WhatsApp): saved names first, me last as "You".
      final names = [
        for (final m in info.members)
          if (m != uid) ref.watch(displayNameProvider(m)),
      ].where((n) => n.isNotEmpty).toList();
      subtitle = [...names, 'You'].join(', ');
    } else if (other != null &&
        other.privacy.lastSeen != PrivacyLevel.nobody &&
        presence != null &&
        !presence.hidden) {
      subtitle = presence.online ? 'online' : lastSeenLabel(presence.lastSeen);
    } else if (other?.isBusiness ?? false) {
      subtitle = 'Business account';
    }
    final blocked =
        otherUid != null && ref.watch(blockedIdsProvider).contains(otherUid);
    final calls = ref.watch(callControllerProvider.notifier);

    final unread = ref.watch(totalUnreadProvider);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pill = dark ? const Color(0xFF1F2633) : Colors.white;
    void openInfo() => context.push(
      info.isGroup ? Routes.chatInfo(info.id) : Routes.user(otherUid!),
    );
    void back() {
      if (embedded) {
        ref.read(selectedChatProvider.notifier).state = null;
        return;
      }
      context.pop();
    }

    Future<void> more() async {
      final repo = ref.read(chatRepositoryProvider);
      final v = await showChoiceSheet<String>(
        context,
        choices: [
          Choice(
            'info',
            info.isGroup ? 'Group info' : 'Contact info',
            icon: Ionicons.informationCircleOutline,
          ),
          const Choice(
            'media',
            'Media, links and docs',
            icon: Ionicons.imagesOutline,
          ),
          const Choice(
            'mute',
            'Mute notifications',
            icon: Ionicons.volumeMuteOutline,
          ),
          const Choice(
            'clear',
            'Clear chat',
            icon: Ionicons.brushOutline,
            destructive: true,
          ),
          if (!info.isGroup && !blocked)
            const Choice(
              'block',
              'Block',
              icon: Ionicons.banOutline,
              destructive: true,
            ),
        ],
      );
      if (!context.mounted || v == null) return;
      switch (v) {
        case 'info':
          openInfo();
        case 'media':
          context.push(Routes.chatMedia(info.id));
        case 'mute':
          await repo.setMuted(uid!, info.id, const Duration(hours: 8));
          if (context.mounted) showSnack(context, 'Muted for 8 hours');
        case 'clear':
          if (await confirm(
            context,
            title: 'Clear this chat?',
            confirmLabel: 'Clear',
            destructive: true,
          )) {
            await repo.clearChat(uid!, info.id);
          }
        case 'block':
          if (other != null &&
              await confirm(
                context,
                title: 'Block ${other.bestName}?',
                message:
                    'Blocked contacts cannot call you or send you messages.',
                confirmLabel: 'Block',
                destructive: true,
              )) {
            await ref.read(profileRepositoryProvider).block(uid!, other);
          }
      }
    }

    Widget pillBox(Widget child) => Material(
      color: pill,
      elevation: dark ? 0 : 1.5,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: child,
    );

    return Material(
      color: dark
          ? scheme.surface.withValues(alpha: 0.96)
          : const Color(0xFFF6F6F6).withValues(alpha: 0.97),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                pillBox(
                  InkWell(
                    onTap: back,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 9, 12, 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Ionicons.chevronBack,
                            size: 28,
                            color: scheme.onSurface,
                          ),
                          if (unread > 0)
                            Text(
                              unread > 999 ? '999+' : '$unread',
                              style: TextStyle(
                                fontSize: 16,
                                color: scheme.onSurface,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: openInfo,
                    child: Row(
                      children: [
                        StatusAvatar(
                          uid: info.isGroup ? null : otherUid,
                          name: title,
                          photoPath: photo,
                          isGroup: info.isGroup,
                          size: 40,
                          // Distinct from the chat list's tag: both are on screen in the wide layout.
                          heroTag: 'avatar-header-${info.isGroup ? info.id : otherUid}',
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title.isEmpty ? 'Loading...' : title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (subtitle != null)
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: typing.isNotEmpty
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                pillBox(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!info.isGroup &&
                          otherUid != null &&
                          !blocked &&
                          uid != null) ...[
                        if (brand.features.videoCalls)
                          IconButton(
                            tooltip: 'Video call',
                            icon: const Icon(Ionicons.videocamOutline, size: 26),
                            onPressed: () => calls.startCall(
                              context,
                              otherUid!,
                              video: true,
                            ),
                          ),
                        if (brand.features.voiceCalls)
                          IconButton(
                            tooltip: 'Voice call',
                            icon: const Icon(Ionicons.callOutline, size: 23),
                            onPressed: () => calls.startCall(
                              context,
                              otherUid!,
                              video: false,
                            ),
                          ),
                      ],
                      if (info.isGroup && uid != null && !blocked && brand.features.voiceCalls)
                        Builder(
                          builder: (pillContext) => InkWell(
                            onTap: () => _groupCallMenu(pillContext, ref, info, uid),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(Ionicons.videocamOutline, size: 25),
                                const SizedBox(width: 2),
                                Icon(Ionicons.chevronDown, size: 15, color: scheme.onSurfaceVariant),
                              ]),
                            ),
                          ),
                        ),
                      // 1:1 chats keep the WhatsApp pill (video + call);
                      // their options are on the contact screen.
                      if (otherUid == null && !info.isGroup || blocked)
                        IconButton(
                          tooltip: 'More',
                          icon: const Icon(Ionicons.ellipsisVertical),
                          onPressed: more,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pinned message under the header (WhatsApp): pin tile, type icon and a
/// one-line preview. Tap jumps to it; the pin tile unpins.
class _PinnedBar extends ConsumerWidget {
  const _PinnedBar({required this.chatId, required this.onTap});
  final String chatId;
  final void Function(String messageId) onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(pinnedMessageProvider(chatId)).value;
    if (m == null || m.deletedForEveryone) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (IconData? icon, String text) = switch (m.type) {
      MessageType.image => (Ionicons.camera, m.text?.isNotEmpty == true ? m.text! : 'Photo'),
      MessageType.video => (Ionicons.videocam, m.text?.isNotEmpty == true ? m.text! : 'Video'),
      MessageType.voice => (Ionicons.mic, 'Voice message'),
      MessageType.file => (Ionicons.document, m.media?.fileName ?? 'Document'),
      MessageType.location => (Ionicons.location, 'Location'),
      MessageType.contact => (Ionicons.person, 'Contact'),
      MessageType.poll => (Ionicons.statsChart, m.poll?.question ?? 'Poll'),
      _ => (null, m.text ?? ''),
    };
    return Material(
      color: dark ? scheme.surface.withValues(alpha: 0.96) : const Color(0xFFF6F6F6).withValues(alpha: 0.97),
      child: InkWell(
        onTap: () => onTap(m.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: Row(children: [
            Tooltip(
              message: 'Unpin',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => ref.read(chatRepositoryProvider).setMessagePinned(chatId, m.id, ref.read(currentUidProvider)!, false),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Ionicons.pin, size: 18, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
            const SizedBox(width: 12),
            if (icon != null) ...[
              Icon(icon, size: 17, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, color: scheme.onSurface.withValues(alpha: 0.85)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Group call menu under the header pill (WhatsApp): call everyone by
/// voice or video, pick who to call, send a call link, or schedule a call.
Future<void> _groupCallMenu(BuildContext context, WidgetRef ref, ChatInfo info, String uid) async {
  final members = info.members.where((m) => m != uid).toList();
  final calls = ref.read(callControllerProvider.notifier);
  final title = info.groupName ?? 'Group call';
  final action = await showGlassMenu<String>(
    context,
    anchor: anchorOf(context) ?? Rect.fromLTWH(MediaQuery.sizeOf(context).width - 80, 60, 60, 44),
    items: [
      const GlassMenuItem('voice', 'Voice call', icon: Ionicons.callOutline),
      if (ref.read(brandProvider).features.videoCalls) const GlassMenuItem('video', 'Video call', icon: Ionicons.videocamOutline),
      const GlassMenuItem('select', 'Select people', icon: Ionicons.checkmarkCircleOutline, groupStart: true),
      const GlassMenuItem('link', 'Send call link', icon: Ionicons.linkOutline),
      const GlassMenuItem('schedule', 'Schedule call', icon: Ionicons.calendarOutline),
    ],
  );
  if (action == null || !context.mounted) return;
  if (members.isEmpty) {
    showSnack(context, 'There is no one else in this group yet.', error: true);
    return;
  }
  switch (action) {
    case 'voice' || 'video':
      // Small groups ring everyone; larger ones choose who to ring.
      if (members.length <= _kRingAll) {
        await calls.startGroupCall(context, members, video: action == 'video', title: title, photoPath: info.groupPhotoPath);
      } else {
        final picked = await _pickCallMembers(context, ref, members);
        if (picked != null && context.mounted) {
          await calls.startGroupCall(context, picked.uids, video: picked.video, title: title, photoPath: info.groupPhotoPath);
        }
      }
    case 'select':
      final picked = await _pickCallMembers(context, ref, members);
      if (picked != null && context.mounted) {
        await calls.startGroupCall(context, picked.uids, video: picked.video, title: title, photoPath: info.groupPhotoPath);
      }
    case 'link':
      final now = DateTime.now();
      final ok = await runWithProgress(
        context,
        () => ref.read(functionsApiProvider).createMeeting({
          'title': '$title call',
          'participants': members.take(100).toList(),
          'startsAt': now.millisecondsSinceEpoch,
          'endsAt': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
          'type': 'online',
          'reminders': <int>[],
          'chatId': info.id,
        }),
        label: 'Creating call link...',
      );
      if (ok != null && context.mounted) showSnack(context, 'Call link sent to the group');
    case 'schedule':
      context.push(Routes.newMeeting, extra: {'participants': members.take(100).toList(), 'title': '$title call', 'chatId': info.id});
  }
}

/// Ring every member up to this size; above it, pick people first.
const _kRingAll = 7;

/// Bottom sheet listing the group's members with checkboxes, then Voice or
/// Video. Up to 15 people per call.
Future<({List<String> uids, bool video})?> _pickCallMembers(BuildContext context, WidgetRef ref, List<String> members) =>
    showModalBottomSheet<({List<String> uids, bool video})>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CallMembersSheet(members: members),
    );

class _CallMembersSheet extends ConsumerStatefulWidget {
  const _CallMembersSheet({required this.members});
  final List<String> members;

  @override
  ConsumerState<_CallMembersSheet> createState() => _CallMembersSheetState();
}

class _CallMembersSheetState extends ConsumerState<_CallMembersSheet> {
  static const _max = 15;
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final video = ref.watch(brandProvider).features.videoCalls;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(children: [
              const Expanded(child: Text('Select people', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              Text('${_picked.length}/$_max', style: TextStyle(color: scheme.onSurfaceVariant)),
            ]),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: widget.members.length,
              itemBuilder: (_, i) {
                final uid = widget.members[i];
                final on = _picked.contains(uid);
                final profile = ref.watch(userProfileProvider(uid)).value;
                return ListTile(
                  leading: Avatar(name: ref.watch(displayNameProvider(uid)), photoPath: profile?.photoPath, size: 40),
                  title: Text(ref.watch(displayNameProvider(uid))),
                  trailing: Icon(on ? Ionicons.checkmarkCircle : Ionicons.ellipseOutline, color: on ? scheme.primary : scheme.onSurfaceVariant),
                  onTap: () => setState(() {
                    if (on) {
                      _picked.remove(uid);
                    } else if (_picked.length < _max) {
                      _picked.add(uid);
                    } else {
                      showSnack(context, 'Up to $_max people per call.');
                    }
                  }),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, (uids: _picked.toList(), video: false)),
                  icon: const Icon(Ionicons.call),
                  label: const Text('Voice'),
                ),
              ),
              if (video) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, (uids: _picked.toList(), video: true)),
                    icon: const Icon(Ionicons.videocam),
                    label: const Text('Video'),
                  ),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

class _UploadBubble extends ConsumerWidget {
  const _UploadBubble({required this.upload});
  final PendingUpload upload;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final failed = upload.error != null;
    final label = switch (upload.type) {
      MessageType.image => 'Photo',
      MessageType.video => 'Video',
      MessageType.voice => 'Voice message',
      _ => upload.fileName ?? 'Document',
    };
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.fromLTRB(48, 2, 8, 2),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: brand.primary.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(Radii.bubble),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (failed)
              const Icon(Ionicons.alertCircleOutline, color: Colors.white)
            else
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator.adaptive(
                  value: upload.progress == 0 ? null : upload.progress,
                  strokeWidth: 2.4,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
            Gap.w12,
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    failed
                        ? upload.error!
                        : 'Sending ${(upload.progress * 100).round()}%',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (failed) ...[
              IconButton(
                tooltip: 'Retry',
                icon: const Icon(Ionicons.refresh, color: Colors.white),
                onPressed: () =>
                    ref.read(uploadQueueProvider.notifier).retry(upload.id),
              ),
              IconButton(
                tooltip: 'Discard',
                icon: const Icon(Ionicons.close, color: Colors.white),
                onPressed: () =>
                    ref.read(uploadQueueProvider.notifier).cancel(upload.id),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(Gap.lg),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                textAlign: action == null ? TextAlign.center : TextAlign.start,
              ),
            ),
            if (action != null)
              TextButton(onPressed: onAction, child: Text(action!)),
          ],
        ),
      ),
    ),
  );
}

/// Opens (or creates) the direct chat with [otherUid] and navigates to it.
Future<void> openChatWith(
  BuildContext context,
  WidgetRef ref,
  String otherUid,
) async {
  final chatId = await runWithProgress(
    context,
    () => ref.read(chatRepositoryProvider).openDirectChat(otherUid),
    label: 'Opening chat...',
  );
  if (chatId != null && context.mounted) context.push(Routes.chat(chatId));
}
