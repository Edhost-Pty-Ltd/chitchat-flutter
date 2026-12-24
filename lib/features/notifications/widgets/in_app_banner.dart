import '../../chats/domain/message_status.dart' show myReadReceiptsProvider;

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter_inapp_notifications/animations/inapp_notification_animation.dart';
import 'package:flutter_inapp_notifications/flutter_inapp_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../chats/data/chat_repository.dart';
import '../../chats/domain/chat_models.dart';
import '../../chats/providers/chat_providers.dart';
import '../../chats/widgets/chat_tile.dart' show chatTitle;
import '../../chats/widgets/chat_wallpaper.dart';
import '../../chats/widgets/message_bubble.dart';
import '../services/in_app_notice.dart';

/// The app's own notification banner while it is open
/// (flutter_inapp_notifications; MaterialApp.builder wraps the app with
/// InAppNotifications.init()). Slides in from the top. Tap opens the chat,
/// swipe up hides it, swipe down opens a preview of the chat with the
/// keyboard up to reply without leaving the current screen.
class InAppBanner {
  InAppBanner._();

  static InAppNotice? _current;
  static GoRouter? _router;

  static Future<void> show(InAppNotice notice, GoRouter router) async {
    _current = notice;
    _router = router;
    final ctx = router.routerDelegate.navigatorKey.currentContext;
    final dark = ctx != null && Theme.of(ctx).brightness == Brightness.dark;
    InAppNotifications.instance
      ..titleFontSize = 16
      ..descriptionFontSize = 15
      ..textColor = dark ? Colors.white : Colors.black
      ..backgroundColor = dark ? const Color(0xFF26272B) : Colors.white
      ..shadow = true
      ..animationStyle = InAppNotificationsAnimationStyle.custom
      ..customAnimation = _BannerAnimation();
    unawaited(HapticFeedback.lightImpact());
    await InAppNotifications.show(
      title: notice.title,
      description: notice.body,
      leading: Avatar(
        name: notice.title,
        photoPath: notice.photoPath,
        isGroup: notice.isGroup,
        size: 46,
      ),
      duration: const Duration(seconds: 4),
      onTap: () => _open(notice),
    );
  }

  static void _open(InAppNotice n) {
    final router = _router;
    if (router == null) return;
    if (n.isChat) {
      router.push(Routes.chat(n.chatId!));
    } else if (n.type == 'status_reaction' || n.type == 'status_reshare') {
      router.go(Routes.myStatuses);
    }
  }

  static void _swipedDown() {
    final n = _current;
    unawaited(InAppNotifications.dismiss(animation: false));
    final ctx = _router?.routerDelegate.navigatorKey.currentContext;
    if (n == null || !n.isChat || ctx == null) return;
    unawaited(showQuickReply(ctx, n));
  }

  static void _swipedUp() => unawaited(InAppNotifications.dismiss());
}

/// Slide in from the top, below the status bar (the package itself leaves a
/// fixed 40 px), and follow the finger: swipe down to reply, up to hide.
class _BannerAnimation extends InAppNotificationAnimation {
  @override
  Widget buildWidget(
    Widget child,
    AnimationController controller,
    AlignmentGeometry alignment,
  ) {
    return SlideTransition(
      position: Tween(begin: const Offset(0, -2), end: Offset.zero).animate(
        CurvedAnimation(parent: controller, curve: Curves.easeOutCubic),
      ),
      // ClipRRect overrides the package's hardcoded 8 px corner radius.
      child: _Swipeable(
        child: ClipRRect(borderRadius: BorderRadius.circular(22), child: child),
      ),
    );
  }
}

class _Swipeable extends StatefulWidget {
  const _Swipeable({required this.child});
  final Widget child;

  @override
  State<_Swipeable> createState() => _SwipeableState();
}

class _SwipeableState extends State<_Swipeable> {
  double _drag = 0;

  void _end(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final down = _drag > 40 || v > 400;
    final up = _drag < -20 || v < -300;
    setState(() => _drag = 0);
    if (down && (InAppBanner._current?.isChat ?? false)) {
      InAppBanner._swipedDown();
    } else if (up) {
      InAppBanner._swipedUp();
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final dark = InAppNotifications.instance.textColor == Colors.white;
    // The package skips its show animation when the banner has a leading
    // widget (the photo), so it slides in here; hiding uses the package's.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: -1, end: 0),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) =>
          FractionalTranslation(translation: Offset(0, t * 2), child: child),
      child: Padding(
        padding: EdgeInsets.only(
          top: (top - 34).clamp(0.0, 100.0),
          left: 2,
          right: 2,
        ),
        child: Transform.translate(
          offset: Offset(0, _drag < 0 ? _drag : _drag * 0.35),
          child: GestureDetector(
            onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
            onVerticalDragEnd: _end,
            child: Material(
              type: MaterialType.transparency,
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: widget.child,
                  ),
                  // Grabber: swipe down to reply.
                  if (InAppBanner._current?.isChat ?? false)
                    Container(
                      margin: const EdgeInsets.only(bottom: 9),
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: (dark ? Colors.white : Colors.black).withValues(
                          alpha: 0.3,
                        ),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Preview of a chat over the current screen with the keyboard up: the
/// latest messages (unread ones under a divider) and a text field to reply.
/// Tapping the messages opens the full chat.
Future<void> showQuickReply(BuildContext context, InAppNotice notice) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, _, _) => _QuickReply(notice: notice),
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, -0.08),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _QuickReply extends ConsumerStatefulWidget {
  const _QuickReply({required this.notice});
  final InAppNotice notice;

  @override
  ConsumerState<_QuickReply> createState() => _QuickReplyState();
}

class _QuickReplyState extends ConsumerState<_QuickReply> {
  final _text = TextEditingController();
  bool _sending = false;

  /// Unread count when the preview opened, for the divider. The chat is
  /// marked read once a reply is sent, which would otherwise remove it.
  int? _unread;

  String get _chatId => widget.notice.chatId!;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    final uid = ref.read(currentUidProvider);
    if (text.isEmpty || uid == null || _sending) return;
    setState(() => _sending = true);
    final repo = ref.read(chatRepositoryProvider);
    final messages =
        ref.read(messagesProvider(_chatId)).value ?? const <ChatMessage>[];
    final readReceipts = ref.read(myReadReceiptsProvider);
    final row = ref.read(inboxEntryProvider(_chatId)).value;
    final group = row?.isGroup ?? false;
    final nav = Navigator.of(context);
    try {
      // Queued locally when offline, like the chat screen; not awaited so the
      // preview closes at once.
      unawaited(
        repo.sendText(_chatId, uid, text).catchError((Object e) {
          final ctx = ref
              .read(goRouterProvider)
              .routerDelegate
              .navigatorKey
              .currentContext;
          if (ctx != null && ctx.mounted) showError(ctx, e);
        }),
      );
      // Replying reads the chat, as in WhatsApp.
      unawaited(
        repo
            .markSeen(
              _chatId,
              uid,
              messages.take(100),
              group: group,
              shareReads: readReceipts,
              privateReadAt: row?.privateReadAt,
              unread: row?.unreadCount ?? 1,
            )
            .catchError((_) {}),
      );
      nav.pop();
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        showError(context, e);
      }
    }
  }

  void _openChat() {
    Navigator.of(context).pop();
    ref.read(goRouterProvider).push(Routes.chat(_chatId));
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.notice;
    final uid = ref.watch(currentUidProvider);
    final scheme = Theme.of(context).colorScheme;
    final entry = ref.watch(inboxEntryProvider(_chatId)).value;
    _unread ??= entry?.unreadCount;
    final t = entry == null ? null : chatTitle(ref, entry);
    final title = (t == null || t.title == 'Loading...') ? n.title : t.title;
    final isGroup = entry?.isGroup ?? n.isGroup;
    final others = entry?.otherUid == null
        ? const <String>[]
        : [entry!.otherUid!];
    // Newest first from the provider; shown oldest at the top.
    final recent =
        (ref.watch(messagesProvider(_chatId)).value ?? const <ChatMessage>[])
            .where((m) => !m.deletedFor.contains(uid))
            .take(20)
            .toList();
    final unread = (_unread ?? 0).clamp(0, recent.length);
    final ordered = recent.reversed.toList();
    final dividerAt = unread > 0 ? ordered.length - unread : -1;
    final media = MediaQuery.of(context);

    return Material(
      color: Colors.transparent,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Padding(
          padding: EdgeInsets.only(
            top: media.padding.top + 8,
            bottom: media.viewInsets.bottom,
          ),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12, bottom: 8),
                  child: IconButton.filledTonal(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: GestureDetector(
                    onTap: _openChat,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ChatWallpaper(tint: scheme.primary),
                          Column(
                            children: [
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                color: scheme.surface.withValues(alpha: 0.92),
                                child: Text(
                                  title,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: ordered.isEmpty
                                    ? Center(
                                        child: Text(
                                          n.body,
                                          style: TextStyle(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      )
                                    // Bubbles are display only here: a tap anywhere opens the chat.
                                    : IgnorePointer(
                                        child: ListView(
                                          reverse: true,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          children: [
                                            for (
                                              var i = ordered.length - 1;
                                              i >= 0;
                                              i--
                                            ) ...[
                                              MessageBubble(
                                                message: ordered[i],
                                                isMine:
                                                    ordered[i].senderId == uid,
                                                otherMembers: others,
                                                showSender: isGroup,
                                                onLongPress: () {},
                                              ),
                                              if (i == dividerAt)
                                                _UnreadDivider(count: unread),
                                            ],
                                          ],
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _text,
                        autofocus: true,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: 'Message',
                          filled: true,
                          fillColor: scheme.surfaceContainerHighest,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Send',
                      onPressed: _text.text.trim().isEmpty || _sending
                          ? null
                          : _send,
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnreadDivider extends StatelessWidget {
  const _UnreadDivider({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(vertical: 6),
      color: scheme.surface.withValues(alpha: 0.6),
      alignment: Alignment.center,
      child: Text(
        count == 1 ? '1 unread message' : '$count unread messages',
        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
      ),
    );
  }
}
