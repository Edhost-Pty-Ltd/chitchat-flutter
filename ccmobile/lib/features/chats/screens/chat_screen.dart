import '../../safety/chat_safety_banner.dart';

import 'dart:io';
import 'dart:async';

import 'package:chat_bubbles/chat_bubbles.dart' show DateChip, TypingIndicator;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_handler/share_handler.dart';

import '../../status/widgets/status_avatar.dart';
import '../../status/screens/status_composer_screen.dart';
import '../../sharing/incoming_share_sheet.dart';
import '../widgets/chat_tile.dart';
import '../../../app/brand_config.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/storage/local_prefs.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../calls/providers/call_controller.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/chat_repository.dart';
import '../data/message_search.dart';
import '../data/starred_repository.dart';
import '../widgets/chat_search_bar.dart';
import 'starred_messages_screen.dart' show showStarredDetail;
import '../domain/disappearing.dart' show disappearLabel;
import '../widgets/disappearing_sheet.dart';
import '../widgets/scheduled_polls_sheet.dart';
import '../../../core/storage/local_db.dart' show localDbProvider;
import '../data/presence_service.dart';
import '../../notifications/services/push_service.dart';
import '../domain/chat_models.dart';
import '../domain/message_status.dart' show myReadReceiptsProvider;
import '../providers/chat_providers.dart';
import '../providers/voice_playback.dart';
import '../../../core/widgets/ios_chrome.dart';
import '../widgets/chat_wallpaper.dart';
import '../../personalisation/domain/chat_background.dart';
import '../../personalisation/domain/chat_style.dart';
import '../../personalisation/providers/personalisation_providers.dart';
import '../../personalisation/widgets/chat_background_view.dart';
import '../widgets/composer.dart';
import '../widgets/message_bubble.dart';
import '../widgets/report_sheet.dart';
import 'forward_screen.dart';
import '../../media/screens/chat_media_viewer.dart';
import '../providers/chat_wallpaper_store.dart';
import '../../calendar/data/calendar_chat.dart' show isCalendarAccount;
import '../../auth/data/alerts_chat.dart' show isAlertsAccount;
import '../widgets/task_list.dart' show ActiveTasksBar;
import '../../business/screens/business_catalog_screen.dart';
import '../../business/widgets/order_widgets.dart' show OrderStatusBar;
import '../widgets/message_info_sheet.dart';
import '../../calendar/widgets/calendar_account.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../profile/screens/user_profile_screen.dart';
import 'chat_info_screen.dart';

/// Reads [uid]'s profile from the server if the copy on the phone is more
/// than two minutes old, and updates everything showing it.
final _freshProfileProvider = FutureProvider.autoDispose.family<void, String>((
  ref,
  uid,
) async {
  final fresh = await ref
      .read(profileRepositoryProvider)
      .refreshIfOlder(uid, const Duration(minutes: 2));
  if (fresh) ref.invalidate(userProfileProvider(uid));
});

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.chatId, this.embedded = false});
  final String chatId;

  /// Shown inside the wide layout's detail pane: the back button clears the
  /// selection instead of popping a route.
  final bool embedded;
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

/// The wallpaper behind a chat. Per scope (this chat, then all chats) a photo
/// wins over a preset; the preset and photo stores never both hold one scope.
Widget _chatBackground(
  String chatId,
  WidgetRef ref,
  ThemeData theme,
  bool dark,
) {
  final photos = ref.watch(chatWallpapersProvider);
  final presets = ref.watch(chatBackgroundProvider);
  Widget photo(String path) => Stack(
    fit: StackFit.expand,
    children: [
      Image.file(File(path), fit: BoxFit.cover, gaplessPlayback: true),
      if (dark) ColoredBox(color: Colors.black.withValues(alpha: presets.dim)),
    ],
  );
  Widget preset(String id) {
    final p = BackgroundPreset.byId(id);
    return p == null
        ? ChatWallpaper(tint: theme.colorScheme.primary)
        : ChatBackgroundView(preset: p, dim: presets.dim);
  }

  final ownPhoto = photos[chatId];
  if (ownPhoto != null) return photo(ownPhoto);
  final ownPreset = presets.perChat[chatId];
  if (ownPreset != null) return preset(ownPreset);
  final allPhoto = photos[ChatWallpapers.all];
  if (allPhoto != null) return photo(allPhoto);
  final allPreset = presets.global;
  if (allPreset != null) return preset(allPreset);
  return ChatWallpaper(tint: theme.colorScheme.primary);
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  bool _showJump = false;
  String? _highlightId;
  // Bubbles by message id (album id for albums): scrolling to a message.
  final _bubbleKeys = <String, GlobalKey>{};
  // What the list shows now, newest first (messages, albums, day chips).
  List<Object> _items = const [];
  int _revealRun = 0;
  // Search in this chat.
  bool _searching = false;
  String _query = '';
  // Matches among the messages kept on this phone.
  List<ChatMessage> _kept = const [];
  // Which match is current (0 is the newest).
  int _hit = 0;
  Timer? _readDebounce;
  late final PresenceService _presence = ref.read(presenceServiceProvider);
  late final PushService _push = ref.read(pushServiceProvider);
  // Cached: dispose() must not read providers.
  late final VoicePlaybackController _voice = ref.read(
    voicePlaybackProvider.notifier,
  );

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

    // Check if there's pending shared media to send (e.g., after group creation)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPendingShare();
      _consumeJump(ref.read(pendingJumpProvider));
    });
  }

  Future<void> _checkPendingShare() async {
    final pendingMedia = ref.read(pendingGroupShareProvider);
    if (pendingMedia == null) return;

    // Clear the pending share immediately
    ref.read(pendingGroupShareProvider.notifier).state = null;

    // Show the media composer for this chat
    final attachments = pendingMedia.attachments ?? const <SharedAttachment>[];
    if (attachments.isEmpty) return;

    final first = attachments.first;
    if (first?.path == null || first!.path.isEmpty) return;

    final file = File(first.path);
    if (!file.existsSync()) return;

    final isVideo = first.type == SharedAttachmentType.video;

    // Get chat info for the target
    final entry = ref.read(inboxEntryProvider(widget.chatId)).value;
    if (entry == null) return;

    final t = chatTitle(ref, entry);
    final target = ChatMediaTarget(chatId: widget.chatId, title: t.title);

    if (mounted) {
      await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) =>
              StatusMediaComposer(file: file, isVideo: isVideo, chat: target),
        ),
      );
    }
  }

  /// Messages count as read only while this chat is what the person sees:
  /// the app in the foreground and no other screen on top of it.
  bool _visible() {
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return false;
    return ModalRoute.of(context)?.isCurrent ?? true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Back on top (a screen over it closed): read what arrived meanwhile.
    if (ModalRoute.of(context)?.isCurrent ?? false) _scheduleRead();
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
    final messages =
        ref.read(messagesProvider(widget.chatId)).value ?? const [];
    final readReceipts = ref.read(myReadReceiptsProvider);
    final repo = ref.read(chatRepositoryProvider);
    final row = ref.read(inboxEntryProvider(widget.chatId)).value;
    final group =
        ref.read(chatInfoProvider(widget.chatId)).value?.isGroup ?? false;
    // Only while the chat is really on screen (not behind a sheet or with
    // the app in the background): that is when messages count as read.
    if (!_visible()) return;
    _readDebounce = Timer(const Duration(milliseconds: 400), () async {
      await repo
          .markSeen(
            widget.chatId,
            uid,
            messages.take(100),
            group: group,
            shareReads: readReceipts,
            privateReadAt: row?.privateReadAt,
            unread: row?.unreadCount ?? 0,
          )
          .catchError((_) {});
    });
  }

  void _jumpToBottom() => _scroll.animateTo(
    0,
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeOut,
  );

  GlobalKey _keyFor(String id) =>
      _bubbleKeys.putIfAbsent(id, () => GlobalKey(debugLabel: id));

  /// Index in [_items] of the message (inside an album: of the album).
  int _itemIndex(String id) => _items.indexWhere(
    (o) => o is ChatMessage
        ? o.id == id
        : o is AlbumGroup && o.items.any((m) => m.id == id),
  );
  String _keyIdAt(int k) => switch (_items[k]) {
    final ChatMessage m => m.id,
    final AlbumGroup a => a.id,
    _ => '',
  };
  BuildContext? _builtContext(int k) {
    if (k < 0 || k >= _items.length) return null;
    final id = _keyIdAt(k);
    if (id.isEmpty) return null;
    final ctx = _bubbleKeys[id]?.currentContext;
    return ctx != null && ctx.mounted ? ctx : null;
  }

  /// Moves the list towards item [k] when it is not built yet: from the
  /// nearest built item, by its height for every item in between.
  void _nudgeToward(int k) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    var near = -1;
    for (var d = 0; d < _items.length && near < 0; d++) {
      if (_builtContext(k - d) != null) {
        near = k - d;
      } else if (_builtContext(k + d) != null) {
        near = k + d;
      }
    }
    var avg = 90.0;
    if (near >= 0) {
      final h = _builtContext(near)!.size?.height;
      if (h != null) avg = h.clamp(40.0, 400.0);
    }
    final delta = near < 0 ? k * avg - pos.pixels : (k - near) * avg;
    // Older items are further along the (reversed) list.
    _scroll.jumpTo((pos.pixels + delta).clamp(0.0, pos.maxScrollExtent));
  }

  /// Scrolls to a message and highlights it; loads older messages first when
  /// it is not in the list yet. False when it cannot be found.
  Future<bool> _reveal(String id, {bool hold = false}) async {
    final run = ++_revealRun;
    var stalled = 0;
    var lastCount = -1;
    for (var i = 0; i < 30; i++) {
      if (!mounted || run != _revealRun) return false;
      final loaded = ref.read(messagesProvider(widget.chatId)).value;
      if (loaded == null) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      }
      final k = _itemIndex(id);
      if (k >= 0) {
        final ctx = _builtContext(k);
        if (ctx != null && ctx.mounted) {
          await Scrollable.ensureVisible(
            ctx,
            alignment: 0.5,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
          if (!mounted) return false;
          _flash(id, hold: hold);
          return true;
        }
        _nudgeToward(k);
        await WidgetsBinding.instance.endOfFrame;
        continue;
      }
      // Not loaded: ask for the next older page, stop when nothing comes.
      if (loaded.length == lastCount) {
        if (++stalled >= 3) break;
      } else {
        stalled = 0;
      }
      lastCount = loaded.length;
      ref.read(messageWindowProvider(widget.chatId).notifier).loadMore();
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    return false;
  }

  void _flash(String id, {bool hold = false}) {
    setState(() => _highlightId = id);
    if (hold) return;
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _highlightId == id) setState(() => _highlightId = null);
    });
  }

  /// Scroll to a message; if it is gone from the server, show my saved copy
  /// when I starred it.
  Future<void> _jumpToMessage(String id, List<ChatMessage> messages) async {
    final found = await _reveal(id);
    if (found) return;
    if (!mounted) return;
    final saved = ref
        .read(starredProvider)
        .value
        ?.where((s) => s.id == id)
        .firstOrNull;
    if (saved != null) {
      await showStarredDetail(context, saved);
    } else {
      showSnack(context, 'That message is no longer available.');
    }
  }

  void _consumeJump(({String chatId, String messageId})? jump) {
    if (jump == null || jump.chatId != widget.chatId) return;
    ref.read(pendingJumpProvider.notifier).state = null;
    unawaited(_jumpToMessage(jump.messageId, const []));
  }

  // ── Search in this chat ──
  /// Loaded messages plus the ones kept on this phone, newest first.
  List<ChatMessage> _currentHits() {
    if (_query.isEmpty) return const [];
    final uid = ref.read(currentUidProvider) ?? '';
    final loaded =
        ref.read(messagesProvider(widget.chatId)).value ??
        const <ChatMessage>[];
    final clearedAt = ref
        .read(inboxEntryProvider(widget.chatId))
        .value
        ?.clearedAt;
    final blocked = ref.read(blockedIdsProvider);
    final kept = _kept.where(
      (m) =>
          (clearedAt == null ||
              m.createdAt == null ||
              m.createdAt!.isAfter(clearedAt)) &&
          (m.senderId == uid || !blocked.contains(m.senderId)),
    );
    return searchMessages([loaded, kept], _query, uid);
  }

  void _onQuery(String q) {
    final uid = ref.read(currentUidProvider) ?? '';
    setState(() {
      _query = q;
      _hit = 0;
      _kept = q.isEmpty
          ? const []
          : searchCachedMessages(
              ref.read(localDbProvider),
              uid,
              q,
              chatId: widget.chatId,
              keptOnly: true,
            );
      if (q.isEmpty) _highlightId = null;
    });
    unawaited(_goToHit());
  }

  Future<void> _goToHit() async {
    final hits = _currentHits();
    if (hits.isEmpty) return;
    _hit = _hit.clamp(0, hits.length - 1);
    if (!await _reveal(hits[_hit].id, hold: true) && mounted) {
      showSnack(context, 'That message is no longer available.');
    }
  }

  void _step(int by) {
    final n = _currentHits().length;
    if (n == 0) return;
    setState(() => _hit = (_hit + by).clamp(0, n - 1));
    unawaited(_goToHit());
  }

  void _closeSearch() => setState(() {
    _searching = false;
    _query = '';
    _kept = const [];
    _hit = 0;
    _highlightId = null;
  });

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(currentUidProvider) ?? '';
    final chat = ref.watch(chatInfoProvider(widget.chatId));
    final messages = ref.watch(messagesProvider(widget.chatId));
    final uploads = ref
        .watch(uploadQueueProvider)
        .where((u) => u.chatId == widget.chatId)
        .toList();
    // Uploads as rows, oldest first: an album is one row (one grid bubble
    // while it uploads), anything else one row each.
    final uploadRows = <List<PendingUpload>>[];
    for (final u in uploads) {
      final row = u.albumId == null
          ? null
          : uploadRows.where((r) => r.first.albumId == u.albumId).firstOrNull;
      row == null ? uploadRows.add([u]) : row.add(u);
    }
    final uploadingAlbums = {for (final u in uploads) ?u.albumId};
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    ref.listen(messagesProvider(widget.chatId), (_, next) {
      if (next.hasValue) _scheduleRead();
    });
    ref.listen(pendingJumpProvider, (_, next) => _consumeJump(next));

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
    final activeCall = otherUid == null
        ? null
        : ref.watch(activeCallWithProvider(otherUid));
    final blocked =
        otherUid != null && ref.watch(blockedIdsProvider).contains(otherUid);
    ref.watch(anonymousExpiryProvider);
    final isMember = info.members.contains(uid);
    final canSend =
        isMember && !blocked && (!info.onlyAdminsCanSend || info.isAdmin(uid));

    return PopScope(
      // Opened with go() (a link, a share): nothing under it, so the system
      // back gesture goes to the chat list instead of leaving the app.
      // Live: ModalRoute.of rebuilds this when the pages under it change.
      canPop: widget.embedded || !(ModalRoute.of(context)?.isFirst ?? false),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(Routes.chats);
      },
      child: Scaffold(
        backgroundColor: dark
            ? AppColors.chatBackgroundDark
            : AppColors.chatBackground,
        appBar: _searching
            ? ChatSearchBar(
                onQuery: _onQuery,
                onClose: _closeSearch,
                onOlder: () => _step(1),
                onNext: () => _step(-1),
                position: _query.isEmpty
                    ? 0
                    : (_currentHits().isEmpty
                          ? 0
                          : _hit.clamp(0, _currentHits().length - 1) + 1),
                total: _currentHits().length,
              )
            : _ChatAppBar(
                info: info,
                otherUid: otherUid,
                embedded: widget.embedded,
                onSearch: () => setState(() => _searching = true),
              ),
        body: Column(
          children: [
            _PinnedBar(
              chatId: widget.chatId,
              onTap: (id) => _jumpToMessage(id, messages.value ?? const []),
            ),
            // Task lists that have not ended (gone when their time is up).
            ActiveTasksBar(chatId: widget.chatId),
            // Real-time order status banner (1-to-1 chats only).
            // Buyer sees status + Pay button; seller sees status + edit pencil.
            if (!info.isGroup && otherUid != null)
              OrderStatusBar(chatId: widget.chatId),
            if (otherUid != null && otherUid != uid && !blocked)
              _AddContactBanner(otherUid: otherUid),
            // Scam warnings: first-time money request, or a name that copies a contact's.
            if (!info.isGroup &&
                otherUid != null &&
                otherUid != uid &&
                !blocked)
              ChatSafetyBanner(chatId: widget.chatId, otherUid: otherUid),
            Expanded(
              child: ChatStyleScope(
                style: ref.watch(chatStyleForProvider(widget.chatId)),
                child: Stack(
                  children: [
                    Positioned.fill(
                      // Background: this chat's photo or preset, then all chats', else the doodles.
                      child: _chatBackground(widget.chatId, ref, theme, dark),
                    ),
                    AsyncValueView(
                      value: messages,
                      onRetry: () =>
                          ref.invalidate(messagesProvider(widget.chatId)),
                      data: (list) {
                        if (list.isEmpty &&
                            uploads.isEmpty &&
                            activeCall == null) {
                          return EmptyState(
                            icon: Ionicons.handLeftOutline,
                            title: info.isGroup
                                ? 'Say hello to the group'
                                : 'Say hello',
                            message: info.disappearAfterSec > 0
                                ? 'New messages disappear after ${disappearLabel(info.disappearAfterSec)}.'
                                : 'Messages disappear after 72 hours.',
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
                                  senderId: activeCall.isOutgoing
                                      ? uid
                                      : activeCall.otherUid,
                                  type: MessageType.call,
                                  call: {
                                    'callId': activeCall.callId,
                                    'callType': activeCall.isVideo
                                        ? 'video'
                                        : 'audio',
                                    'outcome': 'answered',
                                    'durationSec':
                                        activeCall.connectedAt == null
                                        ? 0
                                        : DateTime.now()
                                              .difference(
                                                activeCall.connectedAt!,
                                              )
                                              .inSeconds,
                                  },
                                  createdAt:
                                      activeCall.connectedAt ?? DateTime.now(),
                                ),
                                ...list,
                              ];
                        // Album items already sent stay inside the uploading grid
                        // until the whole album is sent.
                        final items = _items = _buildItems(
                          uploadingAlbums.isEmpty
                              ? messages
                              : messages
                                    .where(
                                      (m) =>
                                          m.albumId == null ||
                                          m.senderId != uid ||
                                          !uploadingAlbums.contains(m.albumId),
                                    )
                                    .toList(),
                        );
                        return ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.symmetric(vertical: Gap.sm),
                          // +1 for the typing indicator slot at the top (index 0 when reversed)
                          itemCount: items.length + uploadRows.length + 1,
                          itemBuilder: (ctx, i) {
                            // Typing indicator at the top of the conversation (index 0 in reverse list).
                            if (i == 0) {
                              final typing =
                                  ref
                                      .watch(typingProvider(widget.chatId))
                                      .value ??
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
                            if (adjustedI < uploadRows.length) {
                              final row =
                                  uploadRows[uploadRows.length - 1 - adjustedI];
                              final visual =
                                  !kIsWeb &&
                                  row.every(
                                    (u) =>
                                        u.type == MessageType.image ||
                                        u.type == MessageType.video,
                                  );
                              return visual
                                  ? UploadAlbumBubble(
                                      key: ValueKey(
                                        'up_${row.first.albumId ?? row.first.id}',
                                      ),
                                      uploads: row,
                                    )
                                  : _UploadBubble(upload: row.first);
                            }
                            final item = items[adjustedI - uploadRows.length];
                            if (item is DateTime) {
                              return DateChip(
                                date: item,
                                color: Theme.of(context).colorScheme.surface
                                    .withValues(alpha: 0.85),
                              );
                            }
                            // Items are newest first: +1 is older, -1 is newer.
                            final k = adjustedI - uploadRows.length;
                            if (item is AlbumGroup) {
                              return Builder(
                                key: _keyFor(item.id),
                                builder: (albumContext) => AlbumBubble(
                                  album: item,
                                  isMine: item.senderId == uid,
                                  otherMembers: others,
                                  group: info.isGroup,
                                  onOpen: (index) => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => AlbumViewerScreen(
                                        items: item.ordered,
                                        chatId: widget.chatId,
                                      ),
                                    ),
                                  ),
                                  onLongPress: () => _albumActions(
                                    context,
                                    item,
                                    anchor: anchorOf(albumContext),
                                    others: others,
                                  ),
                                ),
                              );
                            }
                            final m = item as ChatMessage;
                            bool sameSender(int j) {
                              if (j < 0 || j >= items.length) return false;
                              final o = items[j];
                              if (o is AlbumGroup) {
                                return o.senderId == m.senderId;
                              }
                              return o is ChatMessage &&
                                  !o.isSystem &&
                                  o.type != MessageType.call &&
                                  o.senderId == m.senderId;
                            }

                            return Builder(
                              key: _keyFor(m.id),
                              builder: (bubbleContext) => MessageBubble(
                                message: m,
                                searchQuery: _searching ? _query : '',
                                // My anonymous posts stay on my side for 10 minutes
                                // (this phone knows); then they look like anyone's.
                                isMine:
                                    m.senderId == uid ||
                                    (m.senderId == ChatRepository.anonymousId &&
                                        ref
                                            .read(chatRepositoryProvider)
                                            .isMyAnonymous(m.id)),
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
            ),
            if (isMember && !blocked && canSend)
              ScheduledPollsBar(chatId: widget.chatId),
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
      ),
    );
  }

  /// Messages (newest first) interleaved with day separators.
  List<Object> _buildItems(List<ChatMessage> list) {
    final out = <Object>[];
    for (var i = 0; i < list.length; i++) {
      var m = list[i];
      // 4+ photos/videos sent together: one grid bubble (WhatsApp album).
      if (AlbumGroup.fits(m)) {
        var j = i + 1;
        while (j < list.length &&
            AlbumGroup.fits(list[j]) &&
            list[j].albumId == m.albumId &&
            list[j].senderId == m.senderId) {
          j++;
        }
        if (j - i >= AlbumGroup.minItems) {
          out.add(AlbumGroup(list.sublist(i, j)));
          i = j - 1;
          m = list[i];
          final day = _day(m.createdAt ?? DateTime.now());
          final next = i + 1 < list.length
              ? _day(list[i + 1].createdAt ?? DateTime.now())
              : null;
          if (next == null || next != day) out.add(day);
          continue;
        }
      }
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

  /// Long press on an album (WhatsApp): reply, forward or save all of it,
  /// or delete it.
  Future<void> _albumActions(
    BuildContext context,
    AlbumGroup album, {
    Rect? anchor,
    List<String> others = const [],
  }) async {
    final uid = ref.read(currentUidProvider)!;
    final at =
        anchor ??
        Rect.fromCenter(
          center: MediaQuery.sizeOf(context).center(Offset.zero),
          width: 200,
          height: 60,
        );
    final action = await showGlassMenu<String>(
      context,
      anchor: at,
      preview: AlbumBubble(
        album: album,
        isMine: album.senderId == uid,
        otherMembers: others,
        onOpen: (_) {},
        onLongPress: () {},
      ),
      items: [
        const GlassMenuItem('reply', 'Reply', icon: Ionicons.arrowUndoOutline),
        const GlassMenuItem(
          'forward',
          'Forward',
          icon: Ionicons.arrowRedoOutline,
        ),
        GlassMenuItem(
          'save',
          'Save all (${album.items.length})',
          icon: Ionicons.downloadOutline,
        ),
        const GlassMenuItem('open', 'View all', icon: Ionicons.imagesOutline),
        const GlassMenuItem(
          'delete',
          'Delete',
          icon: Ionicons.trashOutline,
          destructive: true,
          groupStart: true,
        ),
      ],
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'reply':
        ref.read(composerProvider(widget.chatId).notifier).reply(album.newest);
      case 'forward':
        await ChatMediaActions.forward(
          context,
          ref,
          album.ordered,
          widget.chatId,
        );
      case 'save':
        await ChatMediaActions.save(context, ref, album.ordered);
      case 'open':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                AlbumViewerScreen(items: album.ordered, chatId: widget.chatId),
          ),
        );
      case 'delete':
        await ChatMediaActions.delete(context, ref, album.ordered);
    }
  }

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
    final starred = ref.read(starredIdsProvider).contains(m.id);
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
        // A view-once voice note is not passed on (WhatsApp).
        if (!m.viewOnce && m.type != MessageType.tasks)
          const GlassMenuItem(
            'forward',
            'Forward',
            icon: Ionicons.arrowRedoOutline,
          ),
        if (!m.pending)
          GlassMenuItem(
            'pin',
            m.pinnedAt != null ? 'Unpin' : 'Pin',
            icon: m.pinnedAt != null ? Ionicons.pinOutline : Ionicons.pin,
          ),
        // Starred messages are my private copies. A view-once message has nothing to
        // keep, and a disappearing one must not outlive its timer.
        if (!m.pending && !m.viewOnce && m.expiresAt == null)
          GlassMenuItem(
            'star',
            starred ? 'Unstar' : 'Star',
            icon: starred ? Ionicons.star : Ionicons.starOutline,
          ),
        if ((m.text ?? '').isNotEmpty)
          const GlassMenuItem('copy', 'Copy', icon: Ionicons.copyOutline),
        if (mine && m.type == MessageType.text && !m.pending)
          const GlassMenuItem('edit', 'Edit', icon: Ionicons.createOutline),
        if (mine)
          const GlassMenuItem(
            'info',
            'Info',
            icon: Ionicons.informationCircleOutline,
          ),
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
          await repo.setMessagePinned(
            widget.chatId,
            m.id,
            uid,
            m.pinnedAt == null,
          );
          if (context.mounted) {
            showSnack(
              context,
              m.pinnedAt == null ? 'Message pinned' : 'Message unpinned',
            );
          }
        case 'star':
          final stars = ref.read(starredRepositoryProvider);
          if (starred) {
            await stars.unstar(uid, m.id);
          } else {
            await stars.star(uid, m);
          }
          if (context.mounted) {
            showSnack(
              context,
              starred ? 'Removed from starred' : 'Message starred',
            );
          }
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
          showMessageInfo(context, m, info);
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

  Future<String?> _pickReaction(BuildContext context) => showAppSheet<String>(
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
}

class _ChatAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const _ChatAppBar({
    required this.info,
    required this.otherUid,
    required this.onSearch,
    this.embedded = false,
  });
  final ChatInfo info;
  final String? otherUid;
  final bool embedded;

  /// "Search" in the menu: the header turns into a search bar.
  final VoidCallback onSearch;

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final uid = ref.watch(currentUidProvider);
    final typing = ref.watch(typingProvider(info.id)).value ?? const {};
    final recording = ref.watch(recordingProvider(info.id)).value ?? const {};
    final other = otherUid == null
        ? null
        : ref.watch(userProfileProvider(otherUid!)).value;
    // Business or personal can change when they sign in to the other app:
    // read their profile again on opening the chat (the shop button).
    if (otherUid != null) ref.watch(_freshProfileProvider(otherUid!));
    final self = !info.isGroup && otherUid != null && otherUid == uid;
    final title = info.isGroup
        ? (info.groupName ?? 'Group')
        : self
        ? '${ref.watch(displayNameProvider(otherUid!)).ifEmpty('Me')} (You)'
        : ref.watch(displayNameProvider(otherUid ?? ''));
    final photo = info.isGroup ? info.groupPhotoPath : other?.photoPath;
    final presence = otherUid == null
        ? null
        : ref.watch(presenceProvider(otherUid!)).value;

    String? subtitle;
    if (recording.isNotEmpty) {
      subtitle = info.isGroup
          ? '${recording.map((u) => ref.watch(displayNameProvider(u))).join(', ')} recording audio...'
          : 'recording audio...';
    } else if (typing.isNotEmpty) {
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
    } else if (presence != null &&
        (presence.online || presence.lastSeen != null)) {
      // Only what their privacy lets me read (database rules) and mine allows.
      subtitle = presence.online ? 'online' : lastSeenLabel(presence.lastSeen);
    } else if (other?.isBusiness ?? false) {
      subtitle = 'Business account';
    }
    if ((isCalendarAccount(otherUid) || isAlertsAccount(otherUid)) && typing.isEmpty && recording.isEmpty) {
      subtitle = 'Official ChitChat account';
    }
    if (self) subtitle = 'Message yourself';
    final blocked =
        otherUid != null && ref.watch(blockedIdsProvider).contains(otherUid);
    final calls = ref.watch(callControllerProvider.notifier);

    final unread = ref.watch(totalUnreadProvider);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pill = dark ? const Color(0xFF1F2633) : Colors.white;
    void openInfo() {
      // Desktop: profile / group info as a modal over the chat.
      if (usesModalSheets(context)) {
        showModalScreen<void>(
          context,
          info.isGroup
              ? ChatInfoScreen(chatId: info.id)
              : UserProfileScreen(uid: otherUid!),
        );
        return;
      }
      context.push(
        info.isGroup ? Routes.chatInfo(info.id) : Routes.user(otherUid!),
      );
    }

    void back() {
      if (embedded) {
        ref.read(selectedChatProvider.notifier).state = null;
        return;
      }
      // Opened with go() (a link, a share): nothing under it, so back goes
      // to the chat list instead of doing nothing.
      // Whatever opened the chat (the list, a profile, a link, the shop),
      // back always leaves it: pop when there is a page under it, else go to
      // the chat list.
      final nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop();
      } else {
        context.go(Routes.chats);
      }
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
          const Choice('search', 'Search', icon: Ionicons.searchOutline),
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
          Choice(
            'disappearing',
            info.disappearAfterSec > 0
                ? 'Disappearing: ${disappearLabel(info.disappearAfterSec)}'
                : 'Disappearing messages',
            icon: Ionicons.timerOutline,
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
        case 'search':
          onSearch();
        case 'media':
          context.push(Routes.chatMedia(info.id));
        case 'disappearing':
          await showDisappearingSheet(context, ref, info: info, me: uid!);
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
                title: 'Block ${ref.read(displayNameProvider(other.uid))}?',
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
                        if ((isCalendarAccount(otherUid) || isAlertsAccount(otherUid)))
                          const CalendarAvatar(size: 40)
                        else
                          StatusAvatar(
                            uid: info.isGroup ? null : otherUid,
                            name: title,
                            photoPath: photo,
                            isGroup: info.isGroup,
                            size: 40,
                            // Distinct from the chat list's tag: both are on screen in the wide layout.
                            heroTag:
                                'avatar-header-${info.isGroup ? info.id : otherUid}',
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      title.isEmpty ? 'Loading...' : title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if ((isCalendarAccount(otherUid) || isAlertsAccount(otherUid)))
                                    const VerifiedBadge(size: 16),
                                  if (other?.verifiedBusiness == true)
                                    const Padding(
                                      padding: EdgeInsets.only(left: 4),
                                      child: BusinessVerifiedBadge(size: 16),
                                    ),
                                  if (info.disappearAfterSec > 0) ...[
                                    const SizedBox(width: 6),
                                    Tooltip(
                                      message:
                                          'Disappearing messages: ${disappearLabel(info.disappearAfterSec)}',
                                      child: Icon(
                                        Ionicons.timerOutline,
                                        size: 15,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ],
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
                      // No calls to the official account.
                      if (!info.isGroup &&
                          otherUid != null &&
                          !(isCalendarAccount(otherUid) || isAlertsAccount(otherUid)) &&
                          !self &&
                          !blocked &&
                          uid != null) ...[
                        // Cart / pay button — shown only when the other user is
                        // a business account. Shows "Shop" when no active order,
                        // or the bag/pay icon when an order exists.
                        if (other?.isBusiness ?? false)
                          _CartButton(
                            chatId: info.id,
                            uid: uid,
                            otherUid: otherUid!,
                          ),
                        if (brand.features.videoCalls)
                          IconButton(
                            tooltip: 'Video call',
                            icon: const Icon(
                              Ionicons.videocamOutline,
                              size: 26,
                            ),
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
                      if (info.isGroup &&
                          uid != null &&
                          !blocked &&
                          brand.features.voiceCalls)
                        Builder(
                          builder: (pillContext) => InkWell(
                            onTap: () =>
                                _groupCallMenu(pillContext, ref, info, uid),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                10,
                                10,
                                10,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Ionicons.videocamOutline,
                                    size: 25,
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Ionicons.chevronDown,
                                    size: 15,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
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
/// Direct chat with someone not saved in this phone's contacts (WhatsApp):
/// "Add contact" opens the phone's own new-contact form with their number,
/// "Not now" hides the banner for this person on this phone.
class _AddContactBanner extends ConsumerStatefulWidget {
  const _AddContactBanner({required this.otherUid});
  final String otherUid;

  @override
  ConsumerState<_AddContactBanner> createState() => _AddContactBannerState();
}

class _AddContactBannerState extends ConsumerState<_AddContactBanner> {
  String get _key => 'add_contact_dismissed:${widget.otherUid}';
  late bool _dismissed = ref.read(sharedPrefsProvider).getBool(_key) ?? false;
  bool _opening = false;

  Future<void> _notNow() async {
    setState(() => _dismissed = true);
    await ref.read(sharedPrefsProvider).setBool(_key, true);
  }

  Future<void> _add(String phone, String name) async {
    setState(() => _opening = true);
    try {
      await FlutterContacts.native.showCreator(
        contact: Contact(
          name: name.isEmpty ? null : Name(first: name),
          phones: [Phone(number: phone)],
        ),
      );
      // Ask for access if it was never given, so the saved name shows here.
      final notifier = ref.read(contactsProvider.notifier);
      final perm = ref.read(contactsProvider).value?.permission;
      if (perm == ContactsPermission.granted) {
        await notifier.refresh();
      } else {
        await notifier.requestAccess();
      }
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Could not open the contacts app.', error: true);
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || _dismissed) return const SizedBox.shrink();
    final contacts = ref.watch(contactsProvider);
    // Wait for the phone book: otherwise it would flash for saved people.
    if (!contacts.hasValue) return const SizedBox.shrink();
    final saved = ref.watch(savedNameProvider(widget.otherUid));
    final profile = ref.watch(userProfileProvider(widget.otherUid)).value;
    final phone = profile?.phoneNumber;
    if ((saved != null && saved.isNotEmpty) || phone == null || phone.isEmpty) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: dark
          ? scheme.surface.withValues(alpha: 0.96)
          : const Color(0xFFF6F6F6).withValues(alpha: 0.97),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${prettyPhone(phone)} is not in your contacts',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _opening ? null : _notNow,
                    child: const Text('Not now'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _opening
                        ? null
                        : () => _add(phone, profile?.displayName.trim() ?? ''),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                    label: const Text('Add contact'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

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
      MessageType.image => (
        Ionicons.camera,
        m.text?.isNotEmpty == true ? m.text! : 'Photo',
      ),
      MessageType.video => (
        Ionicons.videocam,
        m.text?.isNotEmpty == true ? m.text! : 'Video',
      ),
      MessageType.voice => (Ionicons.mic, 'Voice message'),
      MessageType.sticker => (Icons.sticky_note_2_outlined, 'Sticker'),
      MessageType.gif => (Icons.gif_box_outlined, 'GIF'),
      MessageType.file => (Ionicons.document, m.media?.fileName ?? 'Document'),
      MessageType.location => (Ionicons.location, 'Location'),
      MessageType.contact => (Ionicons.person, 'Contact'),
      MessageType.poll => (Ionicons.statsChart, m.poll?.question ?? 'Poll'),
      MessageType.tasks => (
        Ionicons.checkboxOutline,
        m.tasks?['title'] as String? ?? 'Task list',
      ),
      MessageType.reminder => (
        Ionicons.alarmOutline,
        m.reminder?['title'] as String? ?? 'Reminder',
      ),
      _ => (null, m.text ?? ''),
    };
    return Material(
      color: dark
          ? scheme.surface.withValues(alpha: 0.96)
          : const Color(0xFFF6F6F6).withValues(alpha: 0.97),
      child: InkWell(
        onTap: () => onTap(m.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: Row(
            children: [
              Tooltip(
                message: 'Unpin',
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => ref
                      .read(chatRepositoryProvider)
                      .setMessagePinned(
                        chatId,
                        m.id,
                        ref.read(currentUidProvider)!,
                        false,
                      ),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: scheme.onSurface.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Ionicons.pin,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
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
                  style: TextStyle(
                    fontSize: 15,
                    color: scheme.onSurface.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Group call menu under the header pill (WhatsApp): call everyone by
/// voice or video, pick who to call, send a call link, or schedule a call.
Future<void> _groupCallMenu(
  BuildContext context,
  WidgetRef ref,
  ChatInfo info,
  String uid,
) async {
  final members = info.members.where((m) => m != uid).toList();
  final calls = ref.read(callControllerProvider.notifier);
  final title = info.groupName ?? 'Group call';
  final action = await showGlassMenu<String>(
    context,
    anchor:
        anchorOf(context) ??
        Rect.fromLTWH(MediaQuery.sizeOf(context).width - 80, 60, 60, 44),
    items: [
      const GlassMenuItem('voice', 'Voice call', icon: Ionicons.callOutline),
      if (ref.read(brandProvider).features.videoCalls)
        const GlassMenuItem(
          'video',
          'Video call',
          icon: Ionicons.videocamOutline,
        ),
      const GlassMenuItem(
        'select',
        'Select people',
        icon: Ionicons.checkmarkCircleOutline,
        groupStart: true,
      ),
      const GlassMenuItem('link', 'Send call link', icon: Ionicons.linkOutline),
      const GlassMenuItem(
        'schedule',
        'Schedule call',
        icon: Ionicons.calendarOutline,
      ),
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
        await calls.startGroupCall(
          context,
          members,
          video: action == 'video',
          title: title,
          photoPath: info.groupPhotoPath,
        );
      } else {
        final picked = await _pickCallMembers(context, ref, members);
        if (picked != null && context.mounted) {
          await calls.startGroupCall(
            context,
            picked.uids,
            video: picked.video,
            title: title,
            photoPath: info.groupPhotoPath,
          );
        }
      }
    case 'select':
      final picked = await _pickCallMembers(context, ref, members);
      if (picked != null && context.mounted) {
        await calls.startGroupCall(
          context,
          picked.uids,
          video: picked.video,
          title: title,
          photoPath: info.groupPhotoPath,
        );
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
      if (ok != null && context.mounted) {
        showSnack(context, 'Call link sent to the group');
      }
    case 'schedule':
      context.push(
        Routes.newMeeting,
        extra: {
          'participants': members.take(100).toList(),
          'title': '$title call',
          'chatId': info.id,
        },
      );
  }
}

/// Ring every member up to this size; above it, pick people first.
const _kRingAll = 7;

/// Bottom sheet listing the group's members with checkboxes, then Voice or
/// Video. Up to 15 people per call.
Future<({List<String> uids, bool video})?> _pickCallMembers(
  BuildContext context,
  WidgetRef ref,
  List<String> members,
) => showAppSheet<({List<String> uids, bool video})>(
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
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Select people',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${_picked.length}/$_max',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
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
                    leading: Avatar(
                      name: ref.watch(displayNameProvider(uid)),
                      photoPath: profile?.photoPath,
                      size: 40,
                    ),
                    title: Text(ref.watch(displayNameProvider(uid))),
                    trailing: Icon(
                      on ? Ionicons.checkmarkCircle : Ionicons.ellipseOutline,
                      color: on ? scheme.primary : scheme.onSurfaceVariant,
                    ),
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
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _picked.isEmpty
                          ? null
                          : () => Navigator.pop(context, (
                              uids: _picked.toList(),
                              video: false,
                            )),
                      icon: const Icon(Ionicons.call),
                      label: const Text('Voice'),
                    ),
                  ),
                  if (video) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _picked.isEmpty
                            ? null
                            : () => Navigator.pop(context, (
                                uids: _picked.toList(),
                                video: true,
                              )),
                        icon: const Icon(Ionicons.videocam),
                        label: const Text('Video'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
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

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

// ─────────────────────────────────────────────────────────────────────────────
// Cart icon button in the AppBar — taps open PaymentSheet for the active order
// ─────────────────────────────────────────────────────────────────────────────

class _CartButton extends ConsumerWidget {
  const _CartButton({
    required this.chatId,
    required this.uid,
    required this.otherUid,
  });
  final String chatId;
  final String uid;
  final String otherUid;

  /// The business's catalog, to shop from it in this chat.
  @override
  Widget build(BuildContext context, WidgetRef ref) => Tooltip(
    message: 'Shop',
    child: IconButton(
      icon: const Icon(Ionicons.storefrontOutline, size: 24),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BusinessCatalogScreen(
            ownerUid: otherUid,
            ownerProfile: ref.read(userProfileProvider(otherUid)).value,
            chatId: chatId,
          ),
        ),
      ),
    ),
  );
}
