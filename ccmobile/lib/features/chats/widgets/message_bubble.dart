import '../../safety/chat_safety_banner.dart';
import '../../safety/link_safety.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';

import '../../../core/media/video_edit.dart';
import '../../gifs/domain/gif.dart';
import '../../gifs/widgets/gif_view.dart';
import '../../stickers/data/sticker_repository.dart';
import '../../stickers/domain/sticker.dart';
import '../../stickers/widgets/sticker_view.dart';
import '../../../core/platform/desktop_files.dart';
import '../../../core/utils/link_preview.dart';

import 'package:chat_bubbles/chat_bubbles.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';
import 'package:ionicons/ionicons.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/highlight_text.dart' show highlightSpans;
import '../../../core/widgets/media_thumbnail.dart';
import '../../calls/providers/call_controller.dart';
import '../../../core/theme/accent_palettes.dart';
import '../../personalisation/domain/chat_style.dart';
import '../../media/screens/chat_media_viewer.dart';
import '../../calendar/data/meeting_repository.dart'
    show meetingProvider, meetingWebUrl;
import '../../calendar/widgets/meeting_share.dart';
import '../providers/chat_providers.dart'
    show
        anonymousExpiryProvider,
        chatInfoProvider,
        messagesProvider,
        PendingUpload,
        uploadQueueProvider;
import '../../media/widgets/storage_image.dart';
import '../../../core/widgets/avatar.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/chat_repository.dart';
import '../data/starred_repository.dart';
import 'meeting_report.dart';
import 'phone_link.dart';
import '../screens/view_once_viewer.dart' show openViewOnceMedia;
import '../domain/chat_models.dart';
import '../domain/message_status.dart';
import '../providers/voice_playback.dart';
import 'composer.dart' show composerProvider;
import 'delivery_ticks.dart';
import 'poll_card.dart';
import 'task_list.dart';
import '../../business/widgets/order_widgets.dart' show OrderMessageCard;
import '../../calendar/widgets/reminder_card.dart';
import 'voice_note.dart' show AudioLinePainter, VoicePlayback, WaveformPainter;
import '../../../core/widgets/app_sheet.dart';
import 'reminder_sheet.dart';
import 'location_card.dart';

// ─── Helpers ──────────────────────────────────────────────────────────────────

/// Wraps a bubble so it hugs short content but never drops below the space
/// its own timestamp + tick row needs, and never passes 75% of the screen.
Widget tightBubble(Widget child, double maxWidth) => ConstrainedBox(
  constraints: BoxConstraints(minWidth: 88, maxWidth: maxWidth),
  child: IntrinsicWidth(child: child),
);

/// One bubble shape for text, replies, deleted messages and calls: mine on
/// the right, theirs on the left, at most 76% wide, hugging short content.
class BubbleShell extends StatelessWidget {
  const BubbleShell({
    super.key,
    required this.isMine,
    required this.color,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.fromLTRB(10, 7, 10, 6),
    this.senderUid,
  });

  final bool isMine;
  final Color color;
  final Widget child;

  /// Group sender shown at the top of the bubble.
  final String? senderUid;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final maxW = MediaQuery.sizeOf(context).width * 0.76;
    final style = ChatStyleScope.of(context);
    final radius = style.radius(isMine);
    final gradient = isMine
        ? style.outgoingGradient(
            Theme.of(context).brightness == Brightness.dark,
          )
        : null;
    final outlined = !isMine && style.incoming == IncomingBubble.outlined;
    return Padding(
      padding: EdgeInsets.only(
        left: isMine ? 56 : 8,
        right: isMine ? 8 : 56,
        top: 2,
        bottom: 2,
      ),
      child: Align(
        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: Material(
            color: color,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: outlined
                  ? BorderSide(color: Theme.of(context).colorScheme.outline)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Ink(
                decoration: gradient == null
                    ? null
                    : BoxDecoration(gradient: gradient),
                child: Padding(
                  padding: padding,
                  child: senderUid == null
                      ? child
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 2,
                                bottom: 2,
                              ),
                              child: SenderLine(uid: senderUid!),
                            ),
                            child,
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Who sent a group message: the name saved in my phone book, or
/// "~ Profile name" plus their number when I have not saved them (WhatsApp).
class SenderLine extends ConsumerWidget {
  const SenderLine({super.key, required this.uid});
  final String uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (uid == 'anonymous') {
      final muted = Theme.of(context).colorScheme.onSurfaceVariant;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.theater_comedy_outlined, size: 15, color: muted),
          const SizedBox(width: 5),
          Text(
            'Anonymous',
            style: TextStyle(
              color: muted,
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      );
    }
    final saved = ref.watch(savedNameProvider(uid));
    final profile = ref.watch(userProfileProvider(uid)).value;
    final colour = _senderColour(uid);
    final name = saved?.isNotEmpty == true
        ? saved!
        : '~ ${profile?.displayName.trim().isNotEmpty == true ? profile!.displayName.trim() : (profile?.phoneNumber ?? '')}';
    final phone =
        saved?.isNotEmpty == true ||
            profile?.displayName.trim().isEmpty != false
        ? null
        : profile?.phoneNumber;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colour,
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
        ),
        if (phone != null) ...[
          const SizedBox(width: 14),
          Text(
            phone,
            maxLines: 1,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12.5,
            ),
          ),
        ],
      ],
    );
  }
}

class _SenderAvatar extends ConsumerWidget {
  const _SenderAvatar({required this.uid});
  final String uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider(uid)).value;
    return Avatar(
      name: ref.watch(displayNameProvider(uid)),
      photoPath: profile?.photoPath,
      size: 30,
    );
  }
}

/// Per-bubble state the time row and the text need without passing it
/// through every bubble type: I starred it, it disappears (a timer icon
/// shows in the time row), and the in-chat search text.
class _BubbleScope extends InheritedWidget {
  const _BubbleScope({
    required this.starred,
    required this.query,
    required this.timed,
    required super.child,
  });
  final bool starred;
  final String query;

  /// The chat's disappearing timer applies to this message (it has an expiresAt).
  final bool timed;
  static _BubbleScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BubbleScope>();
  @override
  bool updateShouldNotify(_BubbleScope old) =>
      starred != old.starred || query != old.query || timed != old.timed;
}

bool _starredIn(BuildContext context) =>
    _BubbleScope.maybeOf(context)?.starred ?? false;
bool _timedIn(BuildContext context) =>
    _BubbleScope.maybeOf(context)?.timed ?? false;

/// Small timer icon in the time row of a disappearing message.
class _TimerGlyph extends StatelessWidget {
  const _TimerGlyph({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 3),
    child: Semantics(
      label: 'Disappearing message',
      child: Icon(Ionicons.timerOutline, size: 11, color: color),
    ),
  );
}

/// "edited 17:12 ✓✓" in the bubble's bottom-right corner.
class _Meta extends StatelessWidget {
  const _Meta({
    required this.ts,
    required this.edited,
    required this.isMine,
    required this.delivery,
    required this.color,
    required this.onDark,
  });
  final String ts;
  final bool edited;
  final bool isMine;
  final MessageDeliveryState delivery;
  final Color color;
  final bool onDark;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      // A star only I see: I saved this message.
      if (_starredIn(context)) ...[
        Icon(Ionicons.star, size: 11, color: color),
        const SizedBox(width: 3),
      ],
      if (_timedIn(context)) _TimerGlyph(color: color),
      if (edited)
        Text(
          'edited  ',
          style: TextStyle(
            fontSize: 11,
            color: color,
            fontStyle: FontStyle.italic,
          ),
        ),
      Text(ts, style: TextStyle(fontSize: 11, color: color)),
      if (isMine) ...[
        const SizedBox(width: 3),
        DeliveryTicks(delivery, size: 15, onDark: onDark),
      ],
    ],
  );
}

/// Message text with the time tucked after the last line (WhatsApp): a
/// blank space the size of the meta row ends the text, and the meta sits in
/// the bottom-right corner over it. Long text wraps above it naturally.
/// When [linkStyle] is supplied, any http(s) URLs in [text] are rendered
/// as tappable links — identical layout geometry in both cases.
class _TextWithMeta extends StatelessWidget {
  const _TextWithMeta({
    required this.text,
    required this.style,
    required this.meta,
    required this.metaWidth,
    this.linkStyle,
  });
  final String text;
  final TextStyle style;

  /// If non-null, URLs are detected and rendered with this style + tap-to-open.
  final TextStyle? linkStyle;
  final Widget meta;
  final double metaWidth;

  static final _urlRe = RegExp(r'https?://[^\s]+');

  List<InlineSpan> _buildSpans(BuildContext context) {
    final ls = linkStyle;
    // The in-chat search text, marked wherever it appears.
    final query = _BubbleScope.maybeOf(context)?.query ?? '';
    const mark = TextStyle(
      backgroundColor: Color(0x80FFC107),
      fontWeight: FontWeight.w700,
    );
    TextSpan plain(String t) => query.isEmpty
        ? TextSpan(text: t, style: style)
        : TextSpan(
            style: style,
            children: highlightSpans(t, query, match: mark),
          );
    if (ls == null) {
      // No link detection — single text span (original behaviour).
      return [plain(text)];
    }

    final spans = <InlineSpan>[];
    int cursor = 0;
    for (final m in _urlRe.allMatches(text)) {
      if (m.start > cursor) {
        // Phone numbers in the text: underlined, tap for chat / call.
        spans.addAll(phoneSpans(context, text.substring(cursor, m.start), ls, plain));
      }
      final url = m.group(0)!;
      spans.add(
        TextSpan(
          text: url,
          style: ls,
          recognizer: TapGestureRecognizer()
            ..onTap = () => openLinkSafely(context, url),
        ),
      );
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.addAll(phoneSpans(context, text.substring(cursor), ls, plain));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text.rich(
          TextSpan(
            children: [
              ..._buildSpans(context),
              // Invisible spacer: pushes the last line wide enough that the
              // absolutely-positioned timestamp never overlaps any word.
              WidgetSpan(child: SizedBox(width: metaWidth + 8, height: 12)),
            ],
          ),
        ),
      ),
      Positioned(right: 0, bottom: 0, child: meta),
    ],
  );
}

double _metaWidth(
  String ts, {
  required bool edited,
  required bool isMine,
  bool starred = false,
  bool timed = false,
}) =>
    ts.length * 6.6 +
    (edited ? 42 : 0) +
    (isMine ? 19 : 0) +
    (starred ? 14 : 0) +
    (timed ? 14 : 0);

/// Like [_TextWithMeta] but uses [Linkify] so URLs are tappable.
/// A [WidgetSpan] spacer at the end of the text reserves the exact width of
Color _senderColour(String uid) {
  const colours = [
    Color(0xFF1E88E5),
    Color(0xFF43A047),
    Color(0xFFE53935),
    Color(0xFF8E24AA),
    Color(0xFFF4511E),
    Color(0xFF00897B),
    Color(0xFF6D4C41),
  ];
  return colours[uid.hashCode.abs() % colours.length];
}

Color _bubbleBg(BuildContext context, bool isMine, BrandConfig brand) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final style = ChatStyleScope.of(context);
  // The accent theme (Settings > Appearance) changes the brand pair on the theme.
  final colors = Theme.of(context).extension<BrandColors>();
  final primary = colors?.primary ?? brand.primary;
  final accent = colors?.accent ?? brand.accent;
  if (isMine) {
    if (style.outgoing != null) {
      return bubbleBase(style, dark, Colors.transparent);
    }
    return dark
        ? Color.lerp(primary, accent, 0.45)!
        : Color.alphaBlend(accent.withValues(alpha: 0.22), Colors.white);
  }
  return style.incomingFill(dark, accent);
}

/// True when text on this bubble should be light (outgoing bubbles on a dark fill).
bool _onDarkBubble(BuildContext context, bool isMine) {
  if (!isMine) return false;
  final style = ChatStyleScope.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  if (style.outgoing != null) {
    return bubbleBase(style, dark, Colors.white).computeLuminance() <= 0.5;
  }
  return dark;
}

Color _bubbleFg(BuildContext context, bool isMine) =>
    _onDarkBubble(context, isMine)
    ? Colors.white
    : (isMine && ChatStyleScope.of(context).outgoing != null
          ? const Color(0xFF111827)
          : Theme.of(context).colorScheme.onSurface);
Color _bubbleMeta(BuildContext context, bool isMine) =>
    _onDarkBubble(context, isMine)
    ? Colors.white70
    : (isMine && ChatStyleScope.of(context).outgoing != null
          ? const Color(0xFF111827).withValues(alpha: 0.6)
          : Theme.of(context).colorScheme.onSurfaceVariant);
// ─── MessageBubble ─────────────────────────────────────────────────────────────

/// One message row. Uses [BubbleSpecialThree] for plain text,
/// [BubbleReply] for quoted messages, [BubbleNormalAudio] for voice notes,
/// [BubbleReaction] for emoji reactions, and [SwipeableBubble] for
/// swipe-to-reply on every message.
class MessageBubble extends ConsumerWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    required this.otherMembers,
    required this.showSender,
    required this.onLongPress,
    this.onReplyTap,
    this.highlighted = false,
    this.firstInRun = true,
    this.lastInRun = true,
    this.searchQuery = '',
  });
  final ChatMessage message;
  final bool isMine;
  final List<String> otherMembers;
  final bool showSender;

  /// In-chat search text: its matches are marked in the message text.
  final String searchQuery;

  /// First of consecutive messages from one person (their name shows).
  final bool firstInRun;

  /// Last of the run (their avatar shows beside it, in groups).
  final bool lastInRun;

  /// Incoming group message that starts a run: show who sent it.
  bool get _named => showSender && !isMine && firstInRun;
  final VoidCallback onLongPress;
  final void Function(String messageId)? onReplyTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = message;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final brand = ref.watch(brandProvider);
    final uid = ref.watch(currentUidProvider)!;
    final delivery = myMessageStatus(ref, m, otherMembers, group: showSender);

    // System notices and call records stay centred — no bubble, no swipe.
    if (m.isSystem) return _SystemNotice(text: m.text ?? '');
    if (m.type == MessageType.call) {
      return _CallRecord(message: m, isMine: isMine);
    }
    // "Paballo completed cake and socks · 2/7": centred, like a notice.
    if (m.type == MessageType.tasks && m.subtype == 'update') {
      return GestureDetector(
        onLongPress: onLongPress,
        child: TaskUpdateNotice(message: m),
      );
    }

    final bg = _bubbleBg(context, isMine, brand);
    final fg = _bubbleFg(context, isMine);
    final meta = _bubbleMeta(context, isMine);
    final ts = timeOfDay(m.createdAt ?? DateTime.now());

    // ── Core bubble (text / reply / voice / rich) ──────────────────────────
    final starred = ref.watch(
      starredIdsProvider.select((s) => s.contains(m.id)),
    );
    Widget bubble = _BubbleScope(
      starred: starred,
      query: searchQuery,
      timed: m.expiresAt != null,
      child: _buildCore(
        context,
        ref,
        bg,
        fg,
        meta,
        delivery,
        ts,
        uid,
        dark,
        brand,
      ),
    );

    // ── Highlight flash (animated when jumping to a quoted message) ─────────
    if (highlighted) {
      bubble = AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(Radii.bubble),
        ),
        child: bubble,
      );
    }

    // ── Reactions pill attached to the bottom corner of the bubble ──────────
    final reactions = m.reactionSummary
        .map(
          (e) => Reaction(
            emoji: e.key,
            count: e.value,
            isUserReacted: m.reactions[uid] == e.key,
          ),
        )
        .toList();

    if (reactions.isNotEmpty) {
      bubble = Stack(
        clipBehavior: Clip.none,
        children: [
          // Reserve vertical room so the overhanging reaction never covers the next message.
          Padding(padding: const EdgeInsets.only(bottom: 16), child: bubble),
          Positioned(
            bottom: 0,
            right: isMine ? 10 : null,
            left: isMine ? null : 10,
            child: BubbleReaction(
              reactions: reactions,
              backgroundColor: dark
                  ? const Color(0xFF2C2C2E)
                  : const Color(0xFFF0F0F0),
              userReactionColor: brand.primary.withValues(alpha: 0.2),
              onReactionTap: (r) {
                final current = m.reactions[uid];
                ref
                    .read(chatRepositoryProvider)
                    .react(
                      m.chatId,
                      m.id,
                      uid,
                      current == r.emoji ? null : r.emoji,
                    );
              },
              showAddButton: false,
            ),
          ),
        ],
      );
    }

    // ── Group: sender's avatar beside the last message of their run ───────
    if (showSender && !isMine) {
      bubble = Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 3),
            child: SizedBox(
              width: 30,
              height: 30,
              child: lastInRun ? _SenderAvatar(uid: m.senderId) : null,
            ),
          ),
          Expanded(child: bubble),
        ],
      );
    }

    // ── Swipe to reply (SwipeableBubble) ────────────────────────────────────
    return ReplySwipe(
      message: m,
      child: GestureDetector(onLongPress: onLongPress, child: bubble),
    );
  }

  // ── Dispatch to the right bubble widget ────────────────────────────────────

  Widget _buildCore(
    BuildContext context,
    WidgetRef ref,
    Color bg,
    Color fg,
    Color meta,
    MessageDeliveryState delivery,
    String ts,
    String uid,
    bool dark,
    BrandConfig brand,
  ) {
    final m = message;
    final maxW = MediaQuery.sizeOf(context).width * 0.76;

    // Deleted ─────────────────────────────────────────────────────────────────
    if (m.deletedForEveryone) {
      return BubbleShell(
        isMine: isMine,
        color: bg,
        senderUid: _named ? m.senderId : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Ionicons.banOutline, size: 16, color: meta),
            const SizedBox(width: 6),
            Flexible(
              child: _TextWithMeta(
                text: isMine
                    ? 'You deleted this message'
                    : 'This message was deleted',
                style: TextStyle(
                  color: meta,
                  fontStyle: FontStyle.italic,
                  fontSize: 15,
                ),
                metaWidth: _metaWidth(ts, edited: false, isMine: false),
                meta: Text(ts, style: TextStyle(fontSize: 11, color: meta)),
              ),
            ),
          ],
        ),
      );
    }

    // Voice note ───────────────────────────────────────────────────────────────
    if (m.type == MessageType.voice && m.media != null) {
      return _VoiceBubble(
        message: m,
        isMine: isMine,
        bg: bg,
        fg: fg,
        meta: meta,
        delivery: delivery,
        ts: ts,
      );
    }

    // View-once photo or video: a tile, never a preview.
    if (m.viewOnce &&
        (m.type == MessageType.image || m.type == MessageType.video) &&
        m.media != null) {
      return _ViewOnceMediaBubble(
        message: m,
        isMine: isMine,
        otherMembers: otherMembers,
        bg: bg,
        fg: fg,
        meta: meta,
        delivery: delivery,
        ts: ts,
      );
    }
    // Sticker: no bubble, like WhatsApp.
    if (m.type == MessageType.sticker) {
      final sticker = Sticker.fromMessageMap(m.sticker);
      if (sticker != null) {
        return _StickerBubble(
          message: m,
          sticker: sticker,
          isMine: isMine,
          meta: meta,
          delivery: delivery,
          ts: ts,
          sender: _named ? ref.watch(displayNameProvider(m.senderId)) : null,
        );
      }
    }
    // GIF: a looping clip without a bubble. One that is not from Tenor shows as a plain note.
    if (m.type == MessageType.gif) {
      final gif = Gif.fromMessageMap(m.gif);
      if (gif != null) {
        return _GifBubble(
          message: m,
          gif: gif,
          isMine: isMine,
          meta: meta,
          delivery: delivery,
          ts: ts,
          sender: _named ? ref.watch(displayNameProvider(m.senderId)) : null,
        );
      }
    }
    // Audio file: the voice-note player with a progress line, no waveform.
    if (m.type == MessageType.file &&
        m.media?.isAudioFile == true &&
        m.replyTo == null &&
        !m.forwarded &&
        (m.text == null || m.text!.isEmpty)) {
      return _AudioFileBubble(
        message: m,
        isMine: isMine,
        bg: bg,
        fg: fg,
        meta: meta,
        delivery: delivery,
        ts: ts,
      );
    }
    // Reply / quote ────────────────────────────────────────────────────────────
    if (m.replyTo != null) {
      return _ReplyBubble(
        message: m,
        isMine: isMine,
        bg: bg,
        fg: fg,
        meta: meta,
        delivery: delivery,
        ts: ts,
        uid: uid,
        onReplyTap: onReplyTap,
        maxWidth: maxW,
        dark: dark,
        senderUid: _named ? m.senderId : null,
      );
    }

    // Plain text ───────────────────────────────────────────────────────────────
    if (m.type == MessageType.text &&
        !m.forwarded &&
        !m.isAutoReply &&
        !m.isHidden &&
        !(isMine && m.senderId == 'anonymous') &&
        m.statusReply == null) {
      final sender = _named ? ref.watch(displayNameProvider(m.senderId)) : null;
      return _TextBubble(
        message: m,
        isMine: isMine,
        bg: bg,
        fg: fg,
        meta: meta,
        delivery: delivery,
        ts: ts,
        sender: sender,
        maxWidth: maxW,
      );
    }

    // Everything else (image, video, file, poll, catalog, forwarded…) ─────────
    final sender = _named ? ref.watch(displayNameProvider(m.senderId)) : null;
    return _RichBubble(
      message: m,
      isMine: isMine,
      bg: bg,
      fg: fg,
      meta: meta,
      delivery: delivery,
      ts: ts,
      sender: sender,
      dark: dark,
    );
  }
}

// ─── Plain text bubble ─────────────────────────────────────────────────────────

class _TextBubble extends StatelessWidget {
  const _TextBubble({
    required this.message,
    required this.isMine,
    required this.bg,
    required this.fg,
    required this.meta,
    required this.delivery,
    required this.ts,
    required this.sender,
    required this.maxWidth,
  });

  final ChatMessage message;
  final bool isMine;
  final Color bg, fg, meta;
  final MessageDeliveryState delivery;
  final String ts;
  final String? sender;
  final double maxWidth;

  static final _urlRe = RegExp(r'https?://[^\s]+');

  @override
  Widget build(BuildContext context) {
    final onDark = _onDarkBubble(context, isMine);
    final text = message.text ?? '';
    final firstUrl = _urlRe.firstMatch(text)?.group(0);

    final linkStyle = TextStyle(
      color: onDark ? Colors.white : AppColors.blue,
      fontSize: 16 * ChatStyleScope.of(context).textScale,
      height: 1.3,
      decoration: TextDecoration.underline,
    );
    final textStyle = TextStyle(
      color: fg,
      fontSize: 16 * ChatStyleScope.of(context).textScale,
      height: 1.3,
    );
    final metaWidget = _Meta(
      ts: ts,
      edited: message.edited,
      isMine: isMine,
      delivery: delivery,
      color: meta,
      onDark: onDark,
    );

    // ── With URL → WhatsApp-style preview bubble ──────────────────────────
    if (firstUrl != null) {
      return _LinkPreviewBubble(
        message: message,
        isMine: isMine,
        bg: bg,
        fg: fg,
        metaColor: meta,
        delivery: delivery,
        ts: ts,
        url: firstUrl,
        text: text,
        sender: sender,
        textStyle: textStyle,
        linkStyle: linkStyle,
        metaWidget: metaWidget,
        onDark: onDark,
        maxWidth: maxWidth,
      );
    }

    // ── Plain text bubble ─────────────────────────────────────────────────
    return BubbleShell(
      isMine: isMine,
      color: bg,
      child: IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (sender != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: SenderLine(uid: message.senderId),
              ),
            // _TextWithMeta reserves a WidgetSpan spacer at the end of the
            // last text line so the timestamp never overlaps text — even for
            // a single short word like "Ehh" or "Ok".
            _TextWithMeta(
              text: text,
              style: textStyle,
              linkStyle: linkStyle,
              metaWidth: _metaWidth(
                ts,
                edited: message.edited,
                isMine: isMine,
                starred: _starredIn(context),
                timed: _timedIn(context),
              ),
              meta: metaWidget,
            ),
            BubbleSafetyNotes(
              message: message,
              color: meta,
              padding: const EdgeInsets.only(top: 2),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── WhatsApp-style link preview bubble ────────────────────────────────────────
//
//  ┌───────────────────────────────────────┐  bubble (no internal padding)
//  │  [optional: extra text above preview] │
//  │  [OG image — full width, 200 px tall] │
//  │  ┌─────────────────────────────────┐  │
//  │  │  Bold title (2 lines max)       │  │
//  │  │  🔗 domain.com        [favicon] │  │
//  │  │                     19:55 ✓✓   │  │
//  │  └─────────────────────────────────┘  │
//  └───────────────────────────────────────┘
//
// Before metadata loads: shows the URL as a plain clickable link with timestamp.
// After load with no metadata: same (no card).

class _LinkPreviewBubble extends StatefulWidget {
  const _LinkPreviewBubble({
    required this.message,
    required this.isMine,
    required this.bg,
    required this.fg,
    required this.metaColor,
    required this.delivery,
    required this.ts,
    required this.url,
    required this.text,
    required this.sender,
    required this.textStyle,
    required this.linkStyle,
    required this.metaWidget,
    required this.onDark,
    required this.maxWidth,
  });

  final ChatMessage message;
  final bool isMine;
  final Color bg, fg, metaColor;
  final MessageDeliveryState delivery;
  final String ts, url, text;
  final String? sender;
  final TextStyle textStyle, linkStyle;
  final Widget metaWidget;
  final bool onDark;
  final double maxWidth;

  @override
  State<_LinkPreviewBubble> createState() => _LinkPreviewBubbleState();
}

class _LinkPreviewBubbleState extends State<_LinkPreviewBubble> {
  // null = still loading; LinkMeta instance = done (may have no content).
  LinkMeta? _result;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_LinkPreviewBubble old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      setState(() {
        _result = null;
        _done = false;
      });
      _load();
    }
  }

  Future<void> _load() async {
    final r = await fetchLinkMeta(widget.url);
    if (mounted) {
      setState(() {
        _result = r;
        _done = true;
      });
    }
  }

  /// True when the message contains more than just the bare URL.
  bool get _hasExtraText {
    final stripped = widget.text.replaceAll(widget.url, '').trim();
    return stripped.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final radius = ChatStyleScope.of(context).radius(widget.isMine);

    return Padding(
      padding: EdgeInsets.only(
        left: widget.isMine ? 56 : 8,
        right: widget.isMine ? 8 : 56,
        top: 2,
        bottom: 2,
      ),
      child: Align(
        alignment: widget.isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.maxWidth, minWidth: 220),
          child: Material(
            color: widget.bg,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              // Tapping anywhere on the preview opens the URL.
              onTap: _done && _result != null
                  ? () => openLinkSafely(context, widget.url)
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ── Sender name (groups) ───────────────────────────────
                  if (widget.sender != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
                      child: SenderLine(uid: widget.message.senderId),
                    ),

                  BubbleSafetyNotes(
                    message: widget.message,
                    color: widget.metaColor,
                    padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
                  ),
                  // ── Extra caption text above the preview (if any) ──────
                  if (_hasExtraText)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
                      child: Linkify(
                        text: widget.text,
                        style: widget.textStyle,
                        linkStyle: widget.linkStyle,
linkifiers: chatLinkifiers,
                        onOpen: (link) => link is ChatPhoneElement ? showPhoneActions(context, link.e164) : openLinkSafely(
                          context,
                          link.url,
                          displayText: link.text,
                        ),
                      ),
                    ),

                  // ── Preview card once metadata is available ────────────
                  if (_done && _result != null) ...[
                    // OG image — full width, 200 px tall
                    if (_result!.imageUrl != null)
                      Image.network(
                        _result!.imageUrl!,
                        width: double.infinity,
                        height: 200,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),

                    // Info section: title + domain row + timestamp
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Bold title, 2 lines max
                          if (_result!.title != null)
                            Text(
                              _result!.title!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: widget.fg,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                height: 1.25,
                              ),
                            ),

                          const SizedBox(height: 5),

                          // 🔗 domain.com ····················· [favicon]
                          Row(
                            children: [
                              Icon(
                                Icons.link_rounded,
                                size: 13,
                                color: widget.fg.withValues(alpha: 0.55),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  Uri.tryParse(widget.url)?.host ?? widget.url,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: widget.fg.withValues(alpha: 0.55),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              _Favicon(
                                host: Uri.tryParse(widget.url)?.host ?? '',
                              ),
                            ],
                          ),

                          const SizedBox(height: 4),

                          // Timestamp + ticks, right-aligned
                          Align(
                            alignment: Alignment.centerRight,
                            child: widget.metaWidget,
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    // ── Fallback: bare URL + timestamp (loading or no metadata) ──
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 7),
                      child: Stack(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Linkify(
                              text: widget.text,
                              style: widget.textStyle,
                              linkStyle: widget.linkStyle,
linkifiers: chatLinkifiers,
                              onOpen: (link) => link is ChatPhoneElement ? showPhoneActions(context, link.e164) : openLinkSafely(
                                context,
                                link.url,
                                displayText: link.text,
                              ),
                            ),
                          ),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: widget.metaWidget,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Favicon ───────────────────────────────────────────────────────────────────

class _Favicon extends StatelessWidget {
  const _Favicon({required this.host});
  final String host;

  @override
  Widget build(BuildContext context) {
    if (host.isEmpty) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.network(
        'https://www.google.com/s2/favicons?sz=32&domain=$host',
        width: 18,
        height: 18,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }
}

// ─── BubbleReply — quoted message ─────────────────────────────────────────────

class _ReplyBubble extends ConsumerWidget {
  const _ReplyBubble({
    required this.message,
    required this.isMine,
    required this.bg,
    required this.fg,
    required this.meta,
    required this.delivery,
    required this.ts,
    required this.uid,
    required this.onReplyTap,
    required this.maxWidth,
    required this.dark,
    this.senderUid,
  });

  final String? senderUid;
  final ChatMessage message;
  final bool isMine;
  final Color bg, fg, meta;
  final MessageDeliveryState delivery;
  final String ts, uid;
  final void Function(String)? onReplyTap;
  final double maxWidth;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reply = message.replyTo!;
    final me = ref.watch(currentUidProvider);
    final senderName = reply.senderId == me
        ? 'You'
        : ref.watch(displayNameProvider(reply.senderId));
    final preview =
        reply.text ??
        switch (reply.type) {
          'image' => '📷 Photo',
          'video' => '🎥 Video',
          'voice' => '🎤 Voice message',
          'file' => '📎 Document',
          _ => 'Message',
        };

    final replyBg = dark
        ? Colors.white.withValues(alpha: 0.12)
        : bg.withValues(alpha: 0.5);

    final onDark = _onDarkBubble(context, isMine);
    final quoteBorder = reply.senderId == me
        ? const Color(0xFF53BDEB)
        : _senderColour(reply.senderId);
    return BubbleShell(
      isMine: isMine,
      color: bg,
      senderUid: senderUid,
      padding: const EdgeInsets.fromLTRB(5, 5, 5, 6),
      // The quote fills the bubble's width whether the reply is short or
      // long, and the time and ticks sit at the right end.
      child: IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Quoted message: tap to jump to it.
            GestureDetector(
              onTap: reply.messageId.isNotEmpty
                  ? () => onReplyTap?.call(reply.messageId)
                  : null,
              child: Container(
                decoration: BoxDecoration(
                  color: replyBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                clipBehavior: Clip.antiAlias,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(width: 4, color: quoteBorder),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(9, 6, 10, 7),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                senderName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: quoteBorder,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                preview,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: fg.withValues(alpha: 0.75),
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(5, 6, 5, 0),
              child: _TextWithMeta(
                text: message.text ?? '',
                style: TextStyle(color: fg, fontSize: 16, height: 1.3),
                metaWidth: _metaWidth(
                  ts,
                  edited: message.edited,
                  isMine: isMine,
                  starred: _starredIn(context),
                  timed: _timedIn(context),
                ),
                meta: _Meta(
                  ts: ts,
                  edited: message.edited,
                  isMine: isMine,
                  delivery: delivery,
                  color: meta,
                  onDark: onDark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
// ─── BubbleNormalAudio — voice note ───────────────────────────────────────────

class _VoiceBubble extends ConsumerStatefulWidget {
  const _VoiceBubble({
    required this.message,
    required this.isMine,
    required this.bg,
    required this.fg,
    required this.meta,
    required this.delivery,
    required this.ts,
  });

  final ChatMessage message;
  final bool isMine;
  final Color bg, fg, meta;
  final MessageDeliveryState delivery;
  final String ts;

  @override
  ConsumerState<_VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends ConsumerState<_VoiceBubble> {
  // One shared player for all voice notes (only one plays at a time); the
  // controller keeps it going outside the chat and queues following notes.
  final AudioPlayer _player = VoicePlayback.player;
  final List<StreamSubscription<dynamic>> _subs = [];
  Duration _position = Duration.zero;
  Duration? _loadedLength;

  String get _id => widget.message.id;
  bool get _isCurrent =>
      ref.read(voicePlaybackProvider.notifier).isCurrent(_id);

  /// Saved length, else what the player found once loaded.
  Duration get _length {
    final ms = widget.message.media!.durationMs ?? 0;
    if (ms > 0) return Duration(milliseconds: ms);
    return _loadedLength ?? Duration.zero;
  }

  double get _progress {
    final total = _length.inMilliseconds;
    return total == 0 ? 0 : (_position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    _subs
      ..add(
        _player.positionStream.listen((p) {
          if (mounted && _isCurrent) setState(() => _position = p);
        }),
      )
      ..add(
        _player.durationStream.listen((d) {
          if (mounted && _isCurrent && d != null) {
            setState(() => _loadedLength = d);
          }
        }),
      );
    // Back to the start once the player moves on (next note, ✕, finished).
    ref.listenManual(
      voicePlaybackProvider.select((s) => s.current?.id == _id),
      (was, now) {
        if ((was ?? false) && !now && mounted) {
          setState(() => _position = Duration.zero);
        }
      },
    );
    if (_isCurrent) _position = _player.position;
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _toggle(bool playing) async {
    final c = ref.read(voicePlaybackProvider.notifier);
    if (playing) {
      await c.pause();
      return;
    }
    try {
      await c.play(
        widget.message,
        from: !_isCurrent && _position > Duration.zero ? _position : null,
      );
      // Played (not just seen): the sender's microphone turns blue. Kept
      // apart from read receipts, as in WhatsApp.
      final uid = ref.read(currentUidProvider);
      final m = widget.message;
      if (uid != null &&
          !widget.isMine &&
          !m.viewOnce &&
          !m.playedBy.containsKey(uid)) {
        unawaited(
          ref
              .read(chatRepositoryProvider)
              .markPlayed(m.chatId, m.id, uid)
              .catchError((_) {}),
        );
      }
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Voice message could not be played', error: true);
      }
    }
  }

  void _seekTo(double ratio) {
    final total = _length;
    if (total == Duration.zero) return;
    final to = Duration(
      milliseconds: (ratio.clamp(0.0, 1.0) * total.inMilliseconds).round(),
    );
    setState(() => _position = to);
    if (_isCurrent) ref.read(voicePlaybackProvider.notifier).seek(to);
  }

  /// Recorded levels resampled to [count] bars (peak per bucket), so long
  /// notes do not turn into a solid block.
  static List<double> _resample(List<double> raw, int count) {
    if (raw.isEmpty) {
      return List<double>.generate(
        count,
        (i) => 0.25 + 0.55 * math.sin(i * 0.65).abs(),
      );
    }
    if (raw.length <= count) return raw;
    final out = <double>[];
    final step = raw.length / count;
    for (var i = 0; i < count; i++) {
      final a = (i * step).floor();
      final b = math.min(raw.length, ((i + 1) * step).ceil());
      var peak = 0.0;
      for (var j = a; j < b; j++) {
        peak = math.max(peak, raw[j]);
      }
      out.add(peak);
    }
    return out;
  }

  /// View once: mark it opened first (the rules allow that one time), then
  /// play. Once it has played it cannot be played again.
  Future<void> _openOnce(bool opened) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    if (opened) {
      showSnack(
        context,
        'View once voice messages can only be played one time.',
      );
      return;
    }
    try {
      await ref
          .read(chatRepositoryProvider)
          .markOpened(widget.message.chatId, _id, uid);
    } catch (e) {
      if (mounted) showError(context, e);
      return;
    }
    await _toggle(false);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    if (w.message.viewOnce) {
      final me = ref.watch(currentUidProvider);
      final current = ref.watch(
        voicePlaybackProvider.select((s) => s.current?.id == _id),
      );
      // The recipient sees the player only while this one play lasts.
      if (w.isMine || !current) {
        final opened = w.isMine
            ? w.message.openedBy.isNotEmpty
            : w.message.openedBy.containsKey(me);
        return _ViewOnceTile(
          isMine: w.isMine,
          opened: opened,
          length: _length,
          bg: w.bg,
          fg: w.fg,
          meta: w.meta,
          delivery: w.delivery,
          ts: w.ts,
          onTap: w.isMine
              ? () => showSnack(
                  context,
                  opened
                      ? 'Opened'
                      : 'View once voice message. They can play it one time.',
                )
              : () => _openOnce(opened),
        );
      }
    }
    final playing = ref.watch(
      voicePlaybackProvider.select((s) => s.playing && s.current?.id == _id),
    );
    final loading = ref.watch(
      voicePlaybackProvider.select((s) => s.loadingId == _id),
    );
    final onDark = _onDarkBubble(context, w.isMine);
    // Our colours, WhatsApp's layout.
    final accent = onDark
        ? Colors.white
        : Theme.of(context).colorScheme.primary;
    final rest = w.fg.withValues(alpha: 0.28);
    final bars = _resample(w.message.media?.waveform ?? const [], 40);
    final shown = playing || _position > Duration.zero ? _position : _length;
    final width = math.min(280.0, MediaQuery.sizeOf(context).width * 0.72);

    final play = Semantics(
      button: true,
      label: playing ? 'Pause voice message' : 'Play voice message',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: loading ? null : () => _toggle(playing),
        child: SizedBox(
          width: 36,
          height: 44,
          child: Center(
            child: loading
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: w.fg.withValues(alpha: 0.75),
                    ),
                  )
                : Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 34,
                    color: w.fg.withValues(alpha: 0.75),
                  ),
          ),
        ),
      ),
    );

    final wave = Expanded(
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Tap or drag on the waveform to seek.
            LayoutBuilder(
              builder: (_, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _seekTo(d.localPosition.dx / box.maxWidth),
                onHorizontalDragUpdate: (d) =>
                    _seekTo(d.localPosition.dx / box.maxWidth),
                child: SizedBox(
                  height: 26,
                  width: box.maxWidth,
                  child: CustomPaint(
                    painter: WaveformPainter(
                      bars,
                      _progress,
                      accent,
                      rest: rest,
                      thumb: accent,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(
                    left: WaveformPainter.thumbRadius,
                  ),
                  child: Text(
                    durationLabel(shown),
                    style: TextStyle(fontSize: 11.5, color: w.meta),
                  ),
                ),
                const Spacer(),
                _Meta(
                  ts: w.ts,
                  edited: false,
                  isMine: w.isMine,
                  delivery: w.delivery,
                  color: w.meta,
                  onDark: onDark,
                ),
              ],
            ),
          ],
        ),
      ),
    );

    // The sender's photo with a mic, on the outer side; while playing it
    // becomes the speed button (1x / 1.5x / 2x), as in WhatsApp.
    final side = playing
        ? _SpeedButton(fg: w.fg)
        : _VoiceAvatar(
            uid: w.message.senderId,
            // Blue once played: by them (my note) or by me (theirs).
            accent:
                (w.isMine
                    ? w.message.playedBy.isNotEmpty
                    : w.message.playedBy.containsKey(
                        ref.watch(currentUidProvider),
                      ))
                ? (onDark ? const Color(0xFF9ED8FF) : AppColors.read)
                : accent,
            micOnRight: w.isMine,
            bubble: w.bg,
          );

    return BubbleShell(
      isMine: w.isMine,
      color: w.bg,
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 5),
      child: SizedBox(
        width: width,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: w.isMine
              ? [
                  side,
                  const SizedBox(width: 6),
                  play,
                  const SizedBox(width: 2),
                  wave,
                ]
              : [
                  play,
                  const SizedBox(width: 2),
                  wave,
                  const SizedBox(width: 10),
                  side,
                ],
        ),
      ),
    );
  }
}

// ─── Sticker ──────────────────────────────────────────────────────────────────

/// A sticker: no bubble, 160 px, with time and ticks in a small pill under it.
/// Tapping one from someone else offers "Save to my stickers".
class _StickerBubble extends ConsumerWidget {
  const _StickerBubble({
    required this.message,
    required this.sticker,
    required this.isMine,
    required this.meta,
    required this.delivery,
    required this.ts,
    required this.sender,
  });
  final ChatMessage message;
  final Sticker sticker;
  final bool isMine;
  final Color meta;
  final MessageDeliveryState delivery;
  final String ts;
  final String? sender;

  Future<void> _showStickerSheet(BuildContext context, WidgetRef ref) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    final myStickers = ref.read(myStickersProvider).value ?? const <Sticker>[];
    final alreadyMine =
        sticker.pack != null ||
        myStickers.any((s) => s.path == sticker.path || s.id == sticker.id);
    await showAppSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant
                      .withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              StickerView(sticker: sticker, size: 130, animate: true),
              const SizedBox(height: 16),
              if (!alreadyMine)
                ListTile(
                  leading: const Icon(Icons.add_circle_outline_rounded),
                  title: const Text('Add to my stickers'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    try {
                      final added = await ref
                          .read(stickerRepositoryProvider)
                          .saveCopy(uid, sticker);
                      if (context.mounted) {
                        showSnack(
                          context,
                          added
                              ? 'Saved to your stickers'
                              : 'Already in your stickers',
                        );
                      }
                    } catch (e) {
                      if (context.mounted) showError(context, e);
                    }
                  },
                ),
              if (alreadyMine && sticker.pack == null)
                ListTile(
                  leading: Icon(
                    Icons.check_circle_outline_rounded,
                    color: Theme.of(ctx).colorScheme.primary,
                  ),
                  title: Text(
                    'In your stickers',
                    style: TextStyle(color: Theme.of(ctx).colorScheme.primary),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onTap: () => Navigator.of(ctx).pop(),
                ),
              ListTile(
                leading: const Icon(Icons.star_outline_rounded),
                title: const Text('Star this message'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  ref.read(starredRepositoryProvider).star(uid, message);
                  showSnack(context, 'Message starred');
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final align = isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    return Padding(
      padding: EdgeInsets.only(
        left: isMine ? 48 : 8,
        right: isMine ? 8 : 48,
        top: 2,
        bottom: 2,
      ),
      child: Align(
        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: align,
          children: [
            if (sender != null && sender!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 2, left: 4, right: 4),
                child: Text(
                  sender!,
                  style: TextStyle(
                    fontSize: 12,
                    color: meta,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            GestureDetector(
              onTap: () => _showStickerSheet(context, ref),
              child: Semantics(
                label: 'Sticker',
                image: true,
                child: StickerView(sticker: sticker, size: 160, animate: false),
              ),
            ),
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(10),
              ),
              child: _Meta(
                ts: ts,
                edited: false,
                isMine: isMine,
                delivery: delivery,
                color: Colors.white,
                onDark: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── GIF ──────────────────────────────────────────────────────────────────────
/// A GIF: no bubble, a muted looping clip with a "GIF" tag and the time in a
/// small pill under it. Tap to see it larger.
class _GifBubble extends StatelessWidget {
  const _GifBubble({
    required this.message,
    required this.gif,
    required this.isMine,
    required this.meta,
    required this.delivery,
    required this.ts,
    required this.sender,
  });
  final ChatMessage message;
  final Gif gif;
  final bool isMine;
  final Color meta;
  final MessageDeliveryState delivery;
  final String ts;
  final String? sender;

  @override
  Widget build(BuildContext context) {
    final align = isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final width = (MediaQuery.sizeOf(context).width * 0.6).clamp(140.0, 260.0);
    return Padding(
      padding: EdgeInsets.only(
        left: isMine ? 48 : 8,
        right: isMine ? 8 : 48,
        top: 2,
        bottom: 2,
      ),
      child: Align(
        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: align,
          children: [
            if (sender != null && sender!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 2, left: 4, right: 4),
                child: Text(
                  sender!,
                  style: TextStyle(
                    fontSize: 12,
                    color: meta,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            GestureDetector(
              onTap: () => showGifFull(context, gif),
              child: GifView(gif: gif, width: width),
            ),
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(10),
              ),
              child: _Meta(
                ts: ts,
                edited: false,
                isMine: isMine,
                delivery: delivery,
                color: Colors.white,
                onDark: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Audio file (not a voice note) ────────────────────────────────────────────

/// An audio file sent as a document. Looks like a voice note (play button,
/// time, speed) with a slim progress line and thumb instead of the waveform,
/// and the file name under it. Plays on the shared voice-note player, so only
/// one thing plays at a time.
class _AudioFileBubble extends ConsumerStatefulWidget {
  const _AudioFileBubble({
    required this.message,
    required this.isMine,
    required this.bg,
    required this.fg,
    required this.meta,
    required this.delivery,
    required this.ts,
  });
  final ChatMessage message;
  final bool isMine;
  final Color bg, fg, meta;
  final MessageDeliveryState delivery;
  final String ts;

  @override
  ConsumerState<_AudioFileBubble> createState() => _AudioFileBubbleState();
}

class _AudioFileBubbleState extends ConsumerState<_AudioFileBubble> {
  final AudioPlayer _player = VoicePlayback.player;
  final List<StreamSubscription<dynamic>> _subs = [];
  Duration _position = Duration.zero;
  Duration? _loadedLength;

  String get _id => widget.message.id;
  bool get _isCurrent =>
      ref.read(voicePlaybackProvider.notifier).isCurrent(_id);

  Duration get _length {
    final ms = widget.message.media!.durationMs ?? 0;
    if (ms > 0) return Duration(milliseconds: ms);
    return _loadedLength ?? Duration.zero;
  }

  double get _progress {
    final total = _length.inMilliseconds;
    return total == 0 ? 0 : (_position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    _subs
      ..add(
        _player.positionStream.listen((p) {
          if (mounted && _isCurrent) setState(() => _position = p);
        }),
      )
      ..add(
        _player.durationStream.listen((d) {
          if (mounted && _isCurrent && d != null) {
            setState(() => _loadedLength = d);
          }
        }),
      );
    ref.listenManual(
      voicePlaybackProvider.select((s) => s.current?.id == _id),
      (was, now) {
        if ((was ?? false) && !now && mounted) {
          setState(() => _position = Duration.zero);
        }
      },
    );
    if (_isCurrent) _position = _player.position;
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _toggle(bool playing) async {
    final c = ref.read(voicePlaybackProvider.notifier);
    if (playing) {
      await c.pause();
      return;
    }
    try {
      await c.play(
        widget.message,
        from: !_isCurrent && _position > Duration.zero ? _position : null,
      );
    } catch (_) {
      if (mounted) {
        showSnack(context, 'This audio file could not be played', error: true);
      }
    }
  }

  void _seekTo(double ratio) {
    final total = _length;
    if (total == Duration.zero) return;
    final to = Duration(
      milliseconds: (ratio.clamp(0.0, 1.0) * total.inMilliseconds).round(),
    );
    setState(() => _position = to);
    if (_isCurrent) ref.read(voicePlaybackProvider.notifier).seek(to);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final playing = ref.watch(
      voicePlaybackProvider.select((s) => s.playing && s.current?.id == _id),
    );
    final loading = ref.watch(
      voicePlaybackProvider.select((s) => s.loadingId == _id),
    );
    final onDark = _onDarkBubble(context, w.isMine);
    final accent = onDark
        ? Colors.white
        : Theme.of(context).colorScheme.primary;
    final shown = playing || _position > Duration.zero ? _position : _length;
    final media = w.message.media!;
    final width = math.min(280.0, MediaQuery.sizeOf(context).width * 0.72);
    final timeLabel = shown > Duration.zero || _length > Duration.zero
        ? durationLabel(shown)
        : (media.size == null ? '' : _sizeLabel(media.size!));

    final play = Semantics(
      button: true,
      label: playing ? 'Pause audio file' : 'Play audio file',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: loading ? null : () => _toggle(playing),
        child: SizedBox(
          width: 36,
          height: 44,
          child: Center(
            child: loading
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: w.fg.withValues(alpha: 0.75),
                    ),
                  )
                : Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 34,
                    color: w.fg.withValues(alpha: 0.75),
                  ),
          ),
        ),
      ),
    );

    final line = Expanded(
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Tap or drag on the line to seek.
            LayoutBuilder(
              builder: (_, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) =>
                    _seekTo(_ratio(d.localPosition.dx, box.maxWidth)),
                onHorizontalDragUpdate: (d) =>
                    _seekTo(_ratio(d.localPosition.dx, box.maxWidth)),
                child: SizedBox(
                  height: 26,
                  width: box.maxWidth,
                  child: CustomPaint(
                    painter: AudioLinePainter(
                      _progress,
                      accent,
                      rest: w.fg.withValues(alpha: 0.28),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(
                    left: AudioLinePainter.thumbRadius,
                  ),
                  child: Text(
                    timeLabel,
                    style: TextStyle(fontSize: 11.5, color: w.meta),
                  ),
                ),
                const Spacer(),
                _Meta(
                  ts: w.ts,
                  edited: false,
                  isMine: w.isMine,
                  delivery: w.delivery,
                  color: w.meta,
                  onDark: onDark,
                ),
              ],
            ),
          ],
        ),
      ),
    );

    // Speed while playing (as on voice notes), a music note otherwise.
    final side = playing
        ? _SpeedButton(fg: w.fg)
        : Container(
            width: _VoiceAvatar.size,
            height: _VoiceAvatar.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.16),
            ),
            child: Icon(Ionicons.musicalNotes, size: 22, color: accent),
          );

    return BubbleShell(
      isMine: w.isMine,
      color: w.bg,
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 5),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: w.isMine
                  ? [
                      side,
                      const SizedBox(width: 6),
                      play,
                      const SizedBox(width: 2),
                      line,
                    ]
                  : [
                      play,
                      const SizedBox(width: 2),
                      line,
                      const SizedBox(width: 10),
                      side,
                    ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 2),
              child: Text(
                media.fileName ?? 'Audio file',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: w.meta),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Touch position to 0..1 along the line, keeping the thumb inset.
  static double _ratio(double dx, double width) {
    const inset = AudioLinePainter.thumbRadius;
    final usable = width - 2 * inset;
    return usable <= 0 ? 0 : ((dx - inset) / usable).clamp(0.0, 1.0);
  }

  static String _sizeLabel(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).round()} KB';
}

/// A view-once voice note: the "1" badge and "Voice message", or "Opened"
/// once played (WhatsApp).
class _ViewOnceTile extends StatelessWidget {
  const _ViewOnceTile({
    required this.isMine,
    required this.opened,
    required this.length,
    required this.bg,
    required this.fg,
    required this.meta,
    required this.delivery,
    required this.ts,
    required this.onTap,
    this.label = 'Voice message',
  });
  final bool isMine, opened;

  /// What it is before it is opened ("Voice message", "Photo · view once").
  final String label;
  final Duration length;
  final Color bg, fg, meta;
  final MessageDeliveryState delivery;
  final String ts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = isMine && dark
        ? Colors.white
        : Theme.of(context).colorScheme.primary;
    final active = !opened;
    final colour = active ? accent : fg.withValues(alpha: 0.55);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: BubbleShell(
        isMine: isMine,
        color: bg,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: colour, width: 1.8),
                // Dashed look of WhatsApp's opened state: just fainter here.
              ),
              child: Text(
                '1',
                style: TextStyle(
                  color: colour,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  opened ? 'Opened' : label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    fontStyle: opened ? FontStyle.italic : null,
                  ),
                ),
                if (!opened && length > Duration.zero)
                  Text(
                    durationLabel(length),
                    style: TextStyle(color: meta, fontSize: 12),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            _Meta(
              ts: ts,
              edited: false,
              isMine: isMine,
              delivery: delivery,
              color: meta,
              onDark: _onDarkBubble(context, isMine),
            ),
          ],
        ),
      ),
    );
  }
}

/// A view-once photo or video: "Photo · view once" for the recipient (opens
/// full screen, once), "View once photo" for the sender, "Opened" after.
class _ViewOnceMediaBubble extends ConsumerWidget {
  const _ViewOnceMediaBubble({
    required this.message,
    required this.isMine,
    required this.otherMembers,
    required this.bg,
    required this.fg,
    required this.meta,
    required this.delivery,
    required this.ts,
  });
  final ChatMessage message;
  final bool isMine;
  final List<String> otherMembers;
  final Color bg, fg, meta;
  final MessageDeliveryState delivery;
  final String ts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider);
    final m = message;
    final photo = m.type == MessageType.image;
    // The sender sees "Opened" once everyone else has opened it.
    final opened = isMine
        ? otherMembers.isNotEmpty && otherMembers.every(m.openedBy.containsKey)
        : m.openedBy.containsKey(me);
    final what = photo ? 'photo' : 'video';
    return _ViewOnceTile(
      isMine: isMine,
      opened: opened,
      length: Duration.zero,
      label: isMine
          ? 'View once $what'
          : '${photo ? 'Photo' : 'Video'} · view once',
      bg: bg,
      fg: fg,
      meta: meta,
      delivery: delivery,
      ts: ts,
      onTap: () {
        if (isMine) {
          showSnack(
            context,
            opened ? 'Opened' : 'View once $what. They can open it one time.',
          );
        } else if (opened) {
          showSnack(context, 'You already opened this $what.');
        } else if (!m.pending) {
          openViewOnceMedia(context, m);
        }
      },
    );
  }
}

/// Sender photo for a voice note with the small mic badge (WhatsApp).
class _VoiceAvatar extends ConsumerWidget {
  const _VoiceAvatar({
    required this.uid,
    required this.accent,
    required this.micOnRight,
    required this.bubble,
  });
  final String uid;
  final Color accent;
  final bool micOnRight;
  final Color bubble;

  static const size = 48.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = ref.watch(userProfileProvider(uid)).value?.photoPath;
    final name = ref.watch(displayNameProvider(uid));
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Avatar(name: name, photoPath: photo, size: size),
          Positioned(
            bottom: -2,
            left: micOnRight ? null : -4,
            right: micOnRight ? -4 : null,
            child: Icon(
              Icons.mic_rounded,
              size: 20,
              color: accent,
              shadows: [Shadow(color: bubble, blurRadius: 3)],
            ),
          ),
        ],
      ),
    );
  }
}

/// While a note plays: 1x / 1.5x / 2x in place of the photo.
class _SpeedButton extends StatefulWidget {
  const _SpeedButton({required this.fg});
  final Color fg;

  @override
  State<_SpeedButton> createState() => _SpeedButtonState();
}

class _SpeedButtonState extends State<_SpeedButton> {
  @override
  Widget build(BuildContext context) {
    final s = VoicePlayback.speed;
    final label = s == s.roundToDouble() ? '${s.toInt()}×' : '$s×';
    return SizedBox(
      width: _VoiceAvatar.size,
      height: _VoiceAvatar.size,
      child: Center(
        child: Material(
          color: widget.fg.withValues(alpha: 0.18),
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () async {
              await VoicePlayback.nextSpeed();
              if (mounted) setState(() {});
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                label,
                style: TextStyle(
                  color: widget.fg,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Custom shell — rich content (image, video, file, poll, catalog…) ─────────
// Visually matches BubbleSpecialThree (same iMessage tail, shadow, colours)
// but can hold any widget as its body.

class _RichBubble extends ConsumerWidget {
  const _RichBubble({
    required this.message,
    required this.isMine,
    required this.bg,
    required this.fg,
    required this.meta,
    required this.delivery,
    required this.ts,
    required this.sender,
    required this.dark,
  });

  final ChatMessage message;
  final bool isMine;
  final Color bg, fg, meta;
  final MessageDeliveryState delivery;
  final String ts;
  final String? sender;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = message;
    final maxW = MediaQuery.sizeOf(context).width * 0.78;
    // Photos, videos and the meeting card fill the bubble (thin frame).
    final mediaOnly =
        ((m.type == MessageType.image || m.type == MessageType.video) &&
            (m.text == null || m.text!.isEmpty)) ||
        m.type == MessageType.meeting ||
        m.type == MessageType.tasks ||
        m.type == MessageType.reminder;

    return Padding(
      padding: EdgeInsets.only(
        left: isMine ? 48 : 8,
        right: isMine ? 8 : 48,
        top: 2,
        bottom: 2,
      ),
      child: Align(
        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: tightBubble(
          Container(
            constraints: BoxConstraints(maxWidth: maxW),
            padding: mediaOnly
                ? const EdgeInsets.all(4)
                : const EdgeInsets.fromLTRB(12, 8, 12, 6),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: ChatStyleScope.of(context).radius(isMine, tail: 4),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.2 : 0.06),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (sender != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: SenderLine(uid: m.senderId),
                  ),
                if (m.forwarded)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Ionicons.arrowRedoOutline, size: 14, color: meta),
                        Gap.w4,
                        Text(
                          'Forwarded',
                          style: TextStyle(
                            color: meta,
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (m.isAutoReply)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      'Automatic reply',
                      style: TextStyle(
                        color: meta,
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                if (m.isHidden)
                  _HiddenTag(
                    message: m,
                    onDark: _onDarkBubble(context, isMine),
                  ),
                if (isMine && m.senderId == 'anonymous')
                  _AnonymousMineTag(message: m, colour: meta),
                if (m.statusReply != null)
                  _StatusQuote(
                    status: m.statusReply!,
                    onDark: _onDarkBubble(context, isMine),
                  ),
                _richBody(context, ref, m),
                BubbleSafetyNotes(
                  message: m,
                  color: meta,
                  padding: const EdgeInsets.only(top: 2),
                ),
                Gap.h4,
                // Time and ticks at the right end, under any width of content.
                Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_timedIn(context)) _TimerGlyph(color: meta),
                      if (m.edited)
                        Text(
                          'edited  ',
                          style: TextStyle(
                            fontSize: 11,
                            color: meta,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      Text(ts, style: TextStyle(fontSize: 11, color: meta)),
                      if (isMine) ...[
                        Gap.w4,
                        DeliveryTicks(
                          delivery,
                          size: 15,
                          onDark: _onDarkBubble(context, isMine),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          maxW,
        ),
      ),
    );
  }

  Widget _richBody(BuildContext context, WidgetRef ref, ChatMessage m) {
    final textStyle = TextStyle(color: fg, fontSize: 15.5, height: 1.3);
    final linkStyle = textStyle.copyWith(
      decoration: TextDecoration.underline,
      color: fg == Colors.white ? Colors.white : AppColors.blue,
    );

    Widget? caption;
    if (m.text != null && m.text!.isNotEmpty && m.type != MessageType.poll) {
      caption = Linkify(
        text: m.text!,
        style: textStyle,
        linkStyle: linkStyle,
linkifiers: chatLinkifiers,
        onOpen: (link) => link is ChatPhoneElement
            ? showPhoneActions(context, link.e164)
            : openLinkSafely(context, link.url, displayText: link.text),
      );
    }

    switch (m.type) {
      case MessageType.image:
      case MessageType.video:
        final media = m.media;
        if (media == null) return caption ?? const SizedBox.shrink();
        final isVideo = m.type == MessageType.video;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              // Every photo and video of the chat, swipeable (WhatsApp).
              onTap: () {
                final all =
                    (ref.read(messagesProvider(m.chatId)).value ??
                            const <ChatMessage>[])
                        .where(
                          (x) =>
                              x.media != null &&
                              !x.deletedForEveryone &&
                              (x.type == MessageType.image ||
                                  x.type == MessageType.video),
                        )
                        .toList()
                        .reversed
                        .toList();
                final items = all.any((x) => x.id == m.id) ? all : [m];
                Navigator.of(context).push(
                  chatMediaViewerRoute(
                    items: items,
                    initial: items
                        .indexWhere((x) => x.id == m.id)
                        .clamp(0, items.length - 1),
                    chatId: m.chatId,
                  ),
                );
              },
              child: MediaThumbnail(
                path: media.path,
                thumbPath: media.thumbPath,
                isVideo: isVideo,
                durationMs: media.durationMs,
                width: 240,
                height: 240,
                // Auto-download choices apply to what I receive, not to what I sent.
                autoGate: !isMine,
                sizeBytes: media.size,
              ),
            ),
            if (caption != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                child: caption,
              ),
          ],
        );

      case MessageType.file:
        final media = m.media;
        if (media == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _FileTile(media: media, fg: fg, meta: meta),
            if (caption != null)
              Padding(padding: const EdgeInsets.only(top: 6), child: caption),
          ],
        );

      case MessageType.contact:
        return _ContactCard(contact: m.contact ?? const {}, fg: fg, meta: meta);

      case MessageType.poll:
        return PollCard(message: m, fg: fg, meta: meta);

      case MessageType.catalog:
        return _CatalogCard(
          item: m.catalogItem ?? const {},
          fg: fg,
          meta: meta,
        );

      case MessageType.order:
        // Paid orders from a catalog (live status); older order requests.
        final order = m.order ?? const <String, dynamic>{};
        if (order['orderId'] is String) {
          return OrderMessageCard(chatId: m.chatId, snapshot: order);
        }
        return _OrderCard(order: order, fg: fg, meta: meta);

      case MessageType.tasks:
        return TaskListCard(message: m);
      case MessageType.reminder:
        return ChatReminderCard(message: m, isMine: isMine);
      case MessageType.meeting:
        // ChitChat Calendar: a personal reminder or a task list's progress.
                if (m.meeting?['kind'] == 'reminder' || m.meeting?['kind'] == 'tasks') {
          return ReminderCard(card: m.meeting!);
        }
        // The report a meeting leaves in the organiser's "You" chat.
        if (m.meeting?['kind'] == 'report') {
          return MeetingReportCard(data: m.meeting!);
        }
        return _MeetingCard(
          meeting: m.meeting ?? const {},
          fg: fg,
          meta: meta,
          reminder: m.subtype == 'reminder',
        );

      case MessageType.location:
        final loc = m.location ?? const {};
        final lat = (loc['lat'] as num?)?.toDouble();
        final lng = (loc['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) {
          return Text(
            (loc['name'] as String?) ?? 'Shared location',
            style: TextStyle(color: fg, fontWeight: FontWeight.w600),
          );
        }
        final live = loc['live'];
        final until = live is Map ? live['until'] : null;
        if (until is Timestamp) {
          return LiveLocationCard(
            chatId: m.chatId,
            messageId: m.id,
            senderId: m.senderId,
            lat: lat,
            lng: lng,
            until: until.toDate(),
            fg: fg,
          );
        }
        return LocationCard(
          lat: lat,
          lng: lng,
          name: (loc['name'] as String?) ?? 'Shared location',
          address: loc['address'] as String?,
          senderId: m.senderId,
          fg: fg,
        );
      case MessageType.text:
      default:
        return caption ??
            Linkify(
              text: m.text ?? '',
              style: textStyle,
              linkStyle: linkStyle,
linkifiers: chatLinkifiers,
              onOpen: (link) => link is ChatPhoneElement
                  ? showPhoneActions(context, link.e164)
                  : openLinkSafely(context, link.url, displayText: link.text),
            );
    }
  }
}

// ─── Shared detail widgets ────────────────────────────────────────────────────

class _SystemNotice extends StatelessWidget {
  const _SystemNotice({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 32),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _CallRecord extends ConsumerWidget {
  const _CallRecord({required this.message, required this.isMine});
  final ChatMessage message;
  final bool isMine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final call = message.call ?? const {};
    final video = call['callType'] == 'video';
    final outcome = call['outcome'] as String? ?? '';
    final duration = (call['durationSec'] as num?)?.toInt();
    final active = ref.watch(callControllerProvider);
    final onThisCall =
        active != null &&
        active.live &&
        (active.callId == call['callId'] ||
            active.otherUid == message.senderId);
    final missed = outcome == 'no_answer' || outcome == 'busy';

    final title = video ? 'Video call' : 'Voice call';
    final String subtitle;
    if (onThisCall) {
      subtitle = 'In call • Tap to return';
    } else {
      subtitle = switch (outcome) {
        'answered' => durationLabel(Duration(seconds: duration ?? 0)),
        'rejected' => isMine ? 'Declined' : 'Missed',
        'busy' => 'Busy',
        'no_answer' => 'No answer',
        _ => 'Missed',
      };
    }

    final brand = ref.watch(brandProvider);
    final bg = _bubbleBg(context, isMine, brand);
    final fg = _bubbleFg(context, isMine);
    final bad = !onThisCall && (missed || outcome == 'rejected');
    final icon = video
        ? (bad ? Ionicons.videocamOffOutline : Ionicons.videocam)
        : (bad
              ? Ionicons.callOutline
              : (isMine ? Ionicons.arrowUpOutline : Ionicons.arrowDownOutline));
    final iconColour = bad
        ? AppColors.danger
        : (onThisCall ? const Color(0xFF25D366) : fg);

    return BubbleShell(
      isMine: isMine,
      color: bg,
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 6),
      onTap: onThisCall
          ? () => ref.read(callControllerProvider.notifier).reopen()
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: iconColour),
          ),
          Gap.w12,
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: fg,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.72),
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 18),
          Text(
            timeOfDay(message.createdAt),
            style: TextStyle(color: fg.withValues(alpha: 0.6), fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// "Sent anonymously · shown as yours for 9:41": after ten minutes this
/// phone forgets the message is mine and shows it as everyone sees it.
class _AnonymousMineTag extends ConsumerWidget {
  const _AnonymousMineTag({required this.message, required this.colour});
  final ChatMessage message;
  final Color colour;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final at = ref.read(chatRepositoryProvider).myAnonymousSentAt(message.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.theater_comedy_rounded, size: 14, color: colour),
          const SizedBox(width: 5),
          Text(
            'Sent anonymously',
            style: TextStyle(
              color: colour,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (at != null)
            CountdownText(
              until: at.add(ChatRepository.anonymousMineFor),
              prefix: ' · yours for ',
              style: TextStyle(
                color: colour,
                fontSize: 12,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              onDone: () => ref.read(anonymousExpiryProvider.notifier).bump(),
            ),
        ],
      ),
    );
  }
}

/// "9:41" counting down to [until] (then [onDone], once).
class CountdownText extends StatefulWidget {
  const CountdownText({
    super.key,
    required this.until,
    this.prefix = '',
    this.style,
    this.onDone,
  });
  final DateTime until;
  final String prefix;
  final TextStyle? style;
  final VoidCallback? onDone;
  @override
  State<CountdownText> createState() => _CountdownTextState();
}

class _CountdownTextState extends State<CountdownText> {
  Timer? _t;
  bool _fired = false;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (!_fired && !DateTime.now().isBefore(widget.until)) {
        _fired = true;
        _t?.cancel();
        widget.onDone?.call();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.until.difference(DateTime.now());
    if (left.isNegative) return const SizedBox.shrink();
    final m = left.inMinutes;
    final sec = (left.inSeconds % 60).toString().padLeft(2, '0');
    return Text('${widget.prefix}$m:$sec', style: widget.style);
  }
}

/// On a hidden group message. The sender sees who it is hidden from; the
/// people who got it only see that it is hidden (never from whom).
class _HiddenTag extends ConsumerWidget {
  const _HiddenTag({required this.message, required this.onDark});
  final ChatMessage message;
  final bool onDark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const violet = Color(0xFF7C3AED);
    final fg = onDark ? Colors.white : violet;
    final me = ref.watch(currentUidProvider);
    final mine = message.senderId == me;
    String label = message.replyTo != null ? 'Hidden reply' : 'Hidden message';
    // Who it is hidden from shows on my phone for ten minutes only.
    final until = message.createdAt?.add(ChatRepository.anonymousMineFor);
    final recent = until != null && DateTime.now().isBefore(until);
    if (mine && (recent || message.createdAt == null)) {
      final members =
          ref.watch(chatInfoProvider(message.chatId)).value?.members ??
          const <String>[];
      final left = members.where((u) => !message.audience.contains(u)).toList();
      if (left.isNotEmpty) {
        final names = [
          for (final u in left.take(3)) ref.watch(displayNameProvider(u)),
        ];
        final more = left.length > 3 ? ' +${left.length - 3}' : '';
        label = 'Hidden from ${names.join(', ')}$more';
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: fg.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Ionicons.eyeOffOutline, size: 13, color: fg),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (mine && recent)
              _RebuildAt(
                until: until,
                child: CountdownText(
                  until: until,
                  prefix: ' · ',
                  style: TextStyle(
                    color: fg,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Rebuilds its parent once at [until] (the hidden tag drops the names).
class _RebuildAt extends StatefulWidget {
  const _RebuildAt({required this.until, required this.child});
  final DateTime until;
  final Widget child;
  @override
  State<_RebuildAt> createState() => _RebuildAtState();
}

class _RebuildAtState extends State<_RebuildAt> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    final left = widget.until.difference(DateTime.now());
    _t = Timer(left.isNegative ? Duration.zero : left, () {
      if (!mounted) return;
      context.visitAncestorElements((e) {
        if (e.widget is _HiddenTag) {
          e.markNeedsBuild();
          return false;
        }
        return true;
      });
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _StatusQuote extends ConsumerWidget {
  const _StatusQuote({required this.status, required this.onDark});
  final Map<String, dynamic> status;
  final bool onDark;

  /// Decoded reply pictures, so scrolling does not decode them again.
  static final _decoded = <String, Uint8List>{};

  static Uint8List? _bytes(String? b64) {
    if (b64 == null || b64.isEmpty) return null;
    final hit = _decoded[b64];
    if (hit != null) return hit;
    try {
      final bytes = base64Decode(b64);
      if (_decoded.length > 80) _decoded.remove(_decoded.keys.first);
      return _decoded[b64] = bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final fg = onDark ? Colors.white : scheme.onSurface;
    final accent = onDark ? Colors.white : scheme.primary;
    final ownerId = status['ownerId'] as String?;
    final statusId = status['statusId'] as String?;
    final type = status['type'] as String?;
    final mediaPath = status['mediaPath'] as String?;
    final thumbPath = status['thumbPath'] as String?;
    final caption = (status['caption'] as String?)?.trim();
    final text = (status['text'] as String?)?.trim();
    final bg = status['backgroundColor'];
    final me = ref.watch(currentUidProvider);
    final owner = ownerId == null
        ? 'Status'
        : ownerId == me
        ? 'My status'
        : '${ref.watch(displayNameProvider(ownerId))} · Status';

    final isVideo = type == 'video';
    final label = (caption != null && caption.isNotEmpty)
        ? caption
        : (type == 'text' && text != null && text.isNotEmpty)
        ? text
        : switch (type) {
            'image' => 'Photo',
            'video' => 'Video',
            'voice' => 'Voice status',
            _ => 'Status',
          };
    final kindIcon = switch (type) {
      'image' => Ionicons.camera,
      'video' => Ionicons.videocam,
      'voice' => Ionicons.mic,
      _ => Ionicons.aperture,
    };

    // The picture: the copy kept on the reply first (it outlives the
    // status), then the status's own files while they still exist.
    final bytes = _bytes(status['thumb'] as String?);
    Widget? picture;
    if (bytes != null) {
      picture = Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
    } else if (type == 'image' && mediaPath != null) {
      picture = StorageImage(thumbPath ?? mediaPath, fit: BoxFit.cover);
    } else if (isVideo && thumbPath != null) {
      picture = StorageImage(thumbPath, fit: BoxFit.cover);
    } else if (type == 'text') {
      picture = ColoredBox(
        color: Color(bg is int ? bg : 0xFF128C7E),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Text(
              text ?? '',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 7,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    } else if (isVideo || type == 'voice') {
      picture = ColoredBox(
        color: Color(bg is int ? bg : 0xFF1F2C34),
        child: Icon(kindIcon, color: Colors.white70, size: 20),
      );
    }

    return GestureDetector(
      onTap: ownerId != null && statusId != null
          ? () => context.push(
              Routes.statusViewer(ownerId, startStatusId: statusId),
            )
          : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        constraints: const BoxConstraints(minWidth: 180),
        decoration: BoxDecoration(
          color: fg.withValues(alpha: onDark ? 0.14 : 0.07),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 4, color: accent),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        owner,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: accent,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            kindIcon,
                            size: 13,
                            color: fg.withValues(alpha: 0.65),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fg.withValues(alpha: 0.8),
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (picture != null)
                SizedBox(
                  width: 52,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      picture,
                      if (isVideo)
                        const Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black45,
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: EdgeInsets.all(3),
                              child: Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                            ),
                          ),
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

class _FileTile extends ConsumerStatefulWidget {
  const _FileTile({required this.media, required this.fg, required this.meta});
  final MediaInfo media;
  final Color fg;
  final Color meta;

  @override
  ConsumerState<_FileTile> createState() => _FileTileState();
}

class _FileTileState extends ConsumerState<_FileTile> {
  bool _busy = false;

  Future<void> _open() async {
    setState(() => _busy = true);
    try {
      final file = await ref
          .read(mediaServiceProvider)
          .download(widget.media.path, fileName: widget.media.fileName);
      final opened = await DesktopFiles.open(file.path);
      if (!opened && mounted) {
        showSnack(context, 'No app on this device can open this file');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.media.fileName ?? 'Document';
    final ext = name.contains('.')
        ? name.split('.').last.toUpperCase()
        : 'FILE';
    return InkWell(
      onTap: _busy ? null : _open,
      child: Container(
        width: 240,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: widget.fg.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.blue.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(6),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : Text(
                      ext.length > 4 ? ext.substring(0, 4) : ext,
                      style: TextStyle(
                        color: widget.fg,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
            Gap.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: widget.fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    [
                      fileSizeLabel(widget.media.size),
                      ext,
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: TextStyle(color: widget.meta, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContactCard extends ConsumerWidget {
  const _ContactCard({
    required this.contact,
    required this.fg,
    required this.meta,
  });
  final Map<String, dynamic> contact;
  final Color fg;
  final Color meta;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = contact['name'] as String? ?? 'Contact';
    final phone = contact['phone'] as String? ?? '';
    final uid = contact['userId'] as String?;
    return SizedBox(
      width: 230,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: fg.withValues(alpha: 0.15),
                child: Icon(Ionicons.person, color: fg),
              ),
              Gap.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(color: fg, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      prettyPhone(phone),
                      style: TextStyle(color: meta, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          Center(
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: fg),
              onPressed: uid == null
                  ? () => launchUrl(Uri.parse('tel:$phone'))
                  : () async {
                      final chatId = await ref
                          .read(chatRepositoryProvider)
                          .openDirectChat(uid);
                      if (context.mounted) context.push(Routes.chat(chatId));
                    },
              child: Text(uid == null ? 'Call' : 'Message'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogCard extends StatelessWidget {
  const _CatalogCard({
    required this.item,
    required this.fg,
    required this.meta,
  });
  final Map<String, dynamic> item;
  final Color fg;
  final Color meta;

  @override
  Widget build(BuildContext context) {
    final image = item['imagePath'] as String?;
    return SizedBox(
      width: 230,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (image != null)
            StorageImage(
              image,
              width: 230,
              height: 150,
              borderRadius: BorderRadius.circular(10),
            ),
          Gap.h8,
          Text(
            item['name'] as String? ?? 'Product',
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          if ((item['price'] as String?)?.isNotEmpty ?? false)
            Text(
              item['price'] as String,
              style: TextStyle(color: fg, fontWeight: FontWeight.w600),
            ),
          if ((item['description'] as String?)?.isNotEmpty ?? false)
            Text(
              item['description'] as String,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: meta, fontSize: 13),
            ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.fg, required this.meta});
  final Map<String, dynamic> order;
  final Color fg;
  final Color meta;

  @override
  Widget build(BuildContext context) {
    final items = (order['items'] as List?)?.whereType().toList() ?? const [];
    return SizedBox(
      width: 230,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Ionicons.cartOutline, color: fg, size: 18),
              Gap.w8,
              Text(
                'Order',
                style: TextStyle(color: fg, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          Gap.h8,
          for (final i in items)
            Text(
              '${i['qty'] ?? i['quantity'] ?? 1} × ${i['name']}  ${i['price'] ?? ''}',
              style: TextStyle(color: fg),
            ),
          if (order['note'] != null) ...[
            Gap.h4,
            Text(
              order['note'] as String,
              style: TextStyle(color: meta, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }
}

/// Meeting invitation / reminder card: a gradient header with the date tile,
/// the title and how it happens; then time, place, host and people; a live
/// countdown ("Starts in 00:42:13", "Live now", "Ended"); and Join,
/// Directions or Details. [reminder]: sent by ChitChat Calendar before it.
class _MeetingCard extends ConsumerStatefulWidget {
  const _MeetingCard({
    required this.meeting,
    required this.fg,
    required this.meta,
    this.reminder = false,
  });
  final Map<String, dynamic> meeting;
  final Color fg;
  final Color meta;
  final bool reminder;

  @override
  ConsumerState<_MeetingCard> createState() => _MeetingCardState();
}

class _MeetingCardState extends ConsumerState<_MeetingCard> {
  Timer? _tick;

  DateTime? _time(String key) {
    final v = widget.meeting[key];
    return v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
  }

  @override
  void initState() {
    super.initState();
    // Ticks only while it matters (the day before, until it ends).
    final starts = _time('startsAt');
    final ends = _time('endsAt') ?? starts;
    if (starts != null && ends != null) {
      final now = DateTime.now();
      if (now.isBefore(ends) &&
          starts.difference(now) < const Duration(hours: 24)) {
        _tick = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          if (DateTime.now().isAfter(ends)) _tick?.cancel();
          setState(() {});
        });
      }
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  static const _months = [
    'JAN',
    'FEB',
    'MAR',
    'APR',
    'MAY',
    'JUN',
    'JUL',
    'AUG',
    'SEP',
    'OCT',
    'NOV',
    'DEC',
  ];

  static String _hms(Duration d) {
    if (d.inDays >= 1) return '${d.inDays}d ${d.inHours.remainder(24)}h';
    final h = d.inHours.toString().padLeft(2, '0');
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  static String _length(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes} min';
    final m = d.inMinutes.remainder(60);
    return m == 0 ? '${d.inHours} h' : '${d.inHours} h $m min';
  }

  @override
  Widget build(BuildContext context) {
    final mt = widget.meeting;
    final brand = ref.watch(brandProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final id = mt['meetingId'] as String?;
    final title = (mt['title'] as String?)?.trim().isNotEmpty == true
        ? mt['title'] as String
        : 'Meeting';
    final starts = _time('startsAt');
    final ends = _time('endsAt') ?? starts;
    final inPerson = mt['type'] == 'in-person';
    final loc = mt['location'] is Map
        ? Map<String, dynamic>.from(mt['location'] as Map)
        : const <String, dynamic>{};
    final place = (loc['name'] as String?) ?? '';
    final address = (loc['address'] as String?) ?? '';
    final host = mt['organizerName'] as String?;
    final people = (mt['people'] as num?)?.toInt();
    final repeat = mt['repeat'] as String?;
    final ended =
        (id == null ? null : ref.watch(meetingProvider(id)).value?.ended) ??
        false;

    final now = DateTime.now();
    final live =
        !ended &&
        starts != null &&
        ends != null &&
        !now.isBefore(starts) &&
        now.isBefore(ends);
    final over = ended || (ends != null && !now.isBefore(ends));
    final left = starts?.difference(now) ?? Duration.zero;
    final canJoin =
        !inPerson && id != null && !over && left <= const Duration(minutes: 10);

    // Status pill in the header.
    final minutes = (mt['minutes'] as num?)?.toInt();
    final pill = over
        ? 'Ended'
        : live
        ? 'Live'
        : widget.reminder
        ? (minutes == 0 ? '🔔 Now' : '⏰ In ${minutes ?? left.inMinutes} min')
        : 'Invitation';

    final g1 = brand.primary;
    final g2 = Color.lerp(brand.primary, brand.accent, 0.85)!;
    final surface = dark ? const Color(0xFF1B2230) : Colors.white;
    final ink = dark ? Colors.white : const Color(0xFF101828);
    final soft = dark ? Colors.white60 : const Color(0xFF667085);

    Widget info(IconData icon, String text, {String? trailing}) => Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: g1.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 15, color: g1),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                text,
                style: TextStyle(
                  color: ink,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  height: 1.25,
                ),
              ),
            ),
          ),
          if (trailing != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 6),
              child: Text(
                trailing,
                style: TextStyle(color: soft, fontSize: 12.5),
              ),
            ),
        ],
      ),
    );

    // Countdown strip.
    Widget? strip;
    if (starts != null && !over) {
      if (live) {
        strip = Row(
          children: [
            const _PulseDot(),
            const SizedBox(width: 8),
            Text(
              'Live now',
              style: TextStyle(color: ink, fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            Text(
              'ends in ${_hms(ends.difference(now))}',
              style: TextStyle(
                color: soft,
                fontSize: 12.5,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        );
      } else if (left < const Duration(days: 7)) {
        final hour = (1 - left.inSeconds / 3600).clamp(0.0, 1.0);
        strip = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.hourglass_top_rounded, size: 15, color: g1),
                const SizedBox(width: 6),
                Text('Starts in ', style: TextStyle(color: soft, fontSize: 13)),
                Text(
                  _hms(left),
                  style: TextStyle(
                    color: ink,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            if (left < const Duration(hours: 1)) ...[
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: hour,
                  minHeight: 5,
                  backgroundColor: g1.withValues(alpha: 0.12),
                  color: g1,
                ),
              ),
            ],
          ],
        );
      }
    }

    Widget action(
      String label,
      IconData icon,
      VoidCallback onTap, {
      bool primary = false,
    }) => Expanded(
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: primary ? LinearGradient(colors: [g1, g2]) : null,
            color: primary ? null : g1.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 17, color: primary ? Colors.white : g1),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: primary ? Colors.white : g1,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final actions = <Widget>[
      if (canJoin)
        action(
          live ? 'Join now' : 'Join',
          Icons.videocam_rounded,
          // Meetings run in the browser, signed in as me.
          () => openMeetingInBrowser(context, ref, id),
          primary: true,
        ),
      if (inPerson && (place.isNotEmpty || address.isNotEmpty))
        action(
          'Directions',
          Icons.near_me_rounded,
          () => launchUrl(
            Uri.https('www.google.com', '/maps/search/', {
              'api': '1',
              'query': address.isNotEmpty ? address : place,
            }),
            mode: LaunchMode.externalApplication,
          ),
          primary: !canJoin,
        ),
      if (id != null)
        action(
          'Details',
          Icons.event_note_rounded,
          () => context.push(Routes.meeting(id)),
        ),
    ];

    return Container(
      width: math.min(290.0, MediaQuery.sizeOf(context).width * 0.74),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: g1.withValues(alpha: dark ? 0.25 : 0.18),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Opacity(
        opacity: over ? 0.72 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Header ──
            Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [g1, g2],
                ),
              ),
              child: Stack(
                children: [
                  // Soft rings, for depth.
                  Positioned(
                    right: -30,
                    top: -40,
                    child: Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
                          width: 18,
                        ),
                      ),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (starts != null)
                        Container(
                          width: 54,
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(13),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 8,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              Text(
                                _months[starts.month - 1],
                                style: TextStyle(
                                  color: g1,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              Text(
                                '${starts.day}',
                                style: const TextStyle(
                                  color: Color(0xFF101828),
                                  fontSize: 23,
                                  fontWeight: FontWeight.w900,
                                  height: 1.1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                pill,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Icon(
                                  inPerson
                                      ? Icons.place_rounded
                                      : Icons.videocam_rounded,
                                  size: 14,
                                  color: Colors.white70,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    inPerson ? 'In person' : 'Online meeting',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // ── Details ──
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (starts != null)
                    info(
                      Icons.schedule_rounded,
                      '${daySeparator(starts)} · ${timeOfDay(starts)}${ends != null && ends.isAfter(starts) ? ' – ${timeOfDay(ends)}' : ''}',
                      trailing: ends != null && ends.isAfter(starts)
                          ? _length(ends.difference(starts))
                          : null,
                    ),
                  if (repeat != null && repeat.isNotEmpty)
                    info(Icons.event_repeat_rounded, repeat),
                  if (inPerson && (place.isNotEmpty || address.isNotEmpty))
                    info(
                      Icons.place_outlined,
                      [place, address].where((x) => x.isNotEmpty).join('\n'),
                    ),
                  if (host != null && host.isNotEmpty)
                    info(
                      Icons.person_outline_rounded,
                      'Hosted by $host',
                      trailing: people != null && people > 1
                          ? '$people people'
                          : null,
                    ),
                  if (strip != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: g1.withValues(alpha: dark ? 0.16 : 0.07),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: strip,
                    ),
                  ],
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          actions[i],
                        ],
                      ],
                    ),
                  ],
                  // The web link: copy, share, or open in the browser
                  // (signed in as me, via a one-time link).
                  if (!inPerson && id != null && !over) ...[
                    const SizedBox(height: 10),
                    _MeetingLinkBar(
                      meetingId: id,
                      title: title,
                      color: g1,
                      ink: ink,
                      soft: soft,
                      dark: dark,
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

/// `chitchat-meetings.netlify.app/meeting/<id>` with Copy, Share and Browser.
class _MeetingLinkBar extends ConsumerWidget {
  const _MeetingLinkBar({
    required this.meetingId,
    required this.title,
    required this.color,
    required this.ink,
    required this.soft,
    required this.dark,
  });
  final String meetingId;
  final String title;
  final Color color;
  final Color ink;
  final Color soft;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Invitees can read the meeting (and its access code); others get the link.
    final meeting = ref.watch(meetingProvider(meetingId)).value;
    final text = meetingInvitationText(meeting, meetingId, title);
    final link = meetingWebUrl(meetingId)
        .replaceFirst(RegExp(r'^https?://'), '');
    Widget icon(IconData i, String tip, VoidCallback onTap) => Tooltip(
      message: tip,
      child: InkResponse(
        onTap: onTap,
        radius: 20,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: color.withValues(alpha: dark ? 0.22 : 0.10),
            shape: BoxShape.circle,
          ),
          child: Icon(i, size: 16, color: dark ? Colors.white : color),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: dark ? 0.35 : 0.18)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.link_rounded, size: 16, color: soft),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              link,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ink,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 4),
          icon(
            Icons.copy_rounded,
            'Copy link',
            () => copyMeetingInvite(context, text),
          ),
          const SizedBox(width: 6),
          Builder(
            builder: (ctx) => icon(
              Icons.ios_share_rounded,
              'Share link',
              () => shareMeetingInvite(ctx, text),
            ),
          ),
          const SizedBox(width: 6),
          icon(
            Icons.open_in_browser_rounded,
            'Open in browser',
            () => openMeetingInBrowser(context, ref, meetingId),
          ),
        ],
      ),
    );
  }
}

/// Red "live" dot that breathes.
class _PulseDot extends StatefulWidget {
  const _PulseDot();
  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.35, end: 1.0).animate(_c),
    child: Container(
      width: 10,
      height: 10,
      decoration: const BoxDecoration(
        color: Color(0xFFE53935),
        shape: BoxShape.circle,
      ),
    ),
  );
}

// ─── Reaction sheet ────────────────────────────────────────────────────────────

Future<void> showReactionDetails(
  BuildContext context,
  WidgetRef ref,
  ChatMessage m,
) => showAppSheet<void>(
  context: context,
  builder: (ctx) => Consumer(
    builder: (ctx, ref, _) {
      final me = ref.watch(currentUidProvider);
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.all(Gap.lg),
              child: Text(
                'Reactions',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final e in m.reactions.entries)
              ListTile(
                leading: Text(e.value, style: const TextStyle(fontSize: 26)),
                title: Text(
                  e.key == me ? 'You' : ref.watch(displayNameProvider(e.key)),
                ),
                subtitle: e.key == me ? const Text('Tap to remove') : null,
                onTap: e.key == me
                    ? () {
                        ref
                            .read(chatRepositoryProvider)
                            .react(m.chatId, m.id, e.key, null);
                        Navigator.pop(ctx);
                      }
                    : null,
              ),
          ],
        ),
      );
    },
  ),
);

// ─── Album — 2+ photos/videos sent together (WhatsApp) ────────────────────────

/// Consecutive photo/video messages of one sender with the same albumId,
/// newest first (as the chat list runs).
class AlbumGroup {
  const AlbumGroup(this.items);
  final List<ChatMessage> items;

  /// Fewer than this stay as single bubbles (WhatsApp).
  static const minItems = 2;

  ChatMessage get newest => items.first;
  String get senderId => newest.senderId;
  String get id => 'album_${newest.albumId}';

  /// In the order they were picked (oldest first).
  List<ChatMessage> get ordered => items.reversed.toList();

  static bool fits(ChatMessage m) =>
      m.albumId != null &&
      !m.deletedForEveryone &&
      m.media != null &&
      (m.type == MessageType.image || m.type == MessageType.video);
}

/// Swipe a message left or right to reply to it (either way, on anyone's
/// message). The reply arrow shows on the side the bubble moves away from.
class ReplySwipe extends ConsumerWidget {
  const ReplySwipe({super.key, required this.message, required this.child});
  final ChatMessage message;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    void reply() =>
        ref.read(composerProvider(message.chatId).notifier).reply(message);
    final circle = dark ? const Color(0xFF2C2C2E) : Colors.white;
    final icon = Icon(
      Ionicons.arrowUndoOutline,
      color: brand.primary,
      size: 20,
    );
    return SwipeableBubble(
      onSwipeRight: reply,
      onSwipeLeft: reply,
      swipeThreshold: 60.0,
      enableHaptics: true,
      rightActionColor: circle,
      leftActionColor: circle,
      rightActionIcon: icon,
      leftActionIcon: icon,
      child: child,
    );
  }
}

/// The grid of an album (WhatsApp): 2 side by side, 3 as one wide on top
/// and two below, 4 or more as 2x2 with "+N" on the last tile.
/// [cell] builds tile i at that size; [more] is the "+N" label or null.
class AlbumGrid extends StatelessWidget {
  const AlbumGrid({
    super.key,
    required this.count,
    required this.width,
    required this.cell,
  });
  final int count;
  final double width;
  final Widget Function(int i, double w, double h, String? more) cell;
  static const gap = 3.0;
  @override
  Widget build(BuildContext context) {
    Widget tile(int i, double w, double h, [String? more]) => ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(width: w, height: h, child: cell(i, w, h, more)),
    );
    final half = (width - gap) / 2;
    if (count <= 1) return tile(0, width, width * 0.8);
    if (count == 2) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tile(0, half, width * 0.66),
          const SizedBox(width: gap),
          tile(1, half, width * 0.66),
        ],
      );
    }
    if (count == 3) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          tile(0, width, width * 0.52),
          const SizedBox(height: gap),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              tile(1, half, half * 0.9),
              const SizedBox(width: gap),
              tile(2, half, half * 0.9),
            ],
          ),
        ],
      );
    }
    final more = count > 4 ? '+${count - 3}' : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            tile(0, half, half),
            const SizedBox(width: gap),
            tile(1, half, half),
          ],
        ),
        const SizedBox(height: gap),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            tile(2, half, half),
            const SizedBox(width: gap),
            tile(3, half, half, more),
          ],
        ),
      ],
    );
  }
}

/// The album as one bubble: a 2x2 grid, the 4th tile "+N" for the rest.
/// Tap a tile to open the album; long press for the album's actions.
class AlbumBubble extends ConsumerWidget {
  const AlbumBubble({
    super.key,
    required this.album,
    required this.isMine,
    required this.otherMembers,
    required this.onOpen,
    required this.onLongPress,
    this.group = false,
  });
  final bool group;
  final AlbumGroup album;
  final bool isMine;
  final List<String> otherMembers;
  final void Function(int index) onOpen;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final bg = _bubbleBg(context, isMine, brand);
    final items = album.ordered;
    final newest = album.newest;
    final delivery = myMessageStatus(ref, newest, otherMembers, group: group);
    final ts = timeOfDay(newest.createdAt ?? DateTime.now());
    final width = math.min(268.0, MediaQuery.sizeOf(context).width * 0.70);
    Widget cell(int i, double w, double h, String? more) {
      final m = items[i];
      return GestureDetector(
        onTap: () => onOpen(i),
        child: Stack(
          fit: StackFit.expand,
          children: [
            MediaThumbnail(
              path: m.media!.path,
              thumbPath: m.media!.thumbPath,
              isVideo: m.type == MessageType.video,
              durationMs: m.media!.durationMs,
              width: w,
              height: h,
              autoGate: !isMine,
              sizeBytes: m.media!.size,
            ),
            if (more != null)
              Container(
                color: Colors.black.withValues(alpha: 0.45),
                alignment: Alignment.center,
                child: Text(
                  more,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    // Swipe either way: reply to the album (its newest item).
    return ReplySwipe(
      message: newest,
      child: Padding(
        padding: EdgeInsets.only(
          left: isMine ? 48 : 8,
          right: isMine ? 8 : 48,
          top: 2,
          bottom: 2,
        ),
        child: Align(
          alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
          child: GestureDetector(
            onLongPress: onLongPress,
            child: Container(
              width: width + 6,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Stack(
                children: [
                  AlbumGrid(count: items.length, width: width, cell: cell),
                  Positioned(
                    right: 8,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: _Meta(
                        ts: ts,
                        edited: false,
                        isMine: isMine,
                        delivery: delivery,
                        color: Colors.white,
                        onDark: true,
                      ),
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

// ─── Uploading photos and videos ──────────────────────────────────────────────
/// Photos and videos on their way, drawn from the files on the phone: the
/// same grid as the album it becomes (one tile when it is a single item),
/// with each tile's progress. A failed tile offers retry and discard.
class UploadAlbumBubble extends ConsumerWidget {
  const UploadAlbumBubble({super.key, required this.uploads});

  /// Oldest first (the order they were picked).
  final List<PendingUpload> uploads;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final bg = _bubbleBg(context, true, brand);
    final width = math.min(268.0, MediaQuery.sizeOf(context).width * 0.70);
    final sent = uploads.where((u) => u.done).length;
    final failed = uploads.where((u) => u.error != null).length;
    final caption = uploads
        .map((u) => u.caption?.trim() ?? '')
        .where((c) => c.isNotEmpty)
        .firstOrNull;
    Widget cell(int i, double w, double h, String? more) {
      final u = uploads[i];
      return Stack(
        fit: StackFit.expand,
        children: [
          _LocalThumb(
            file: u.file,
            isVideo: u.type == MessageType.video,
            width: w,
            height: h,
          ),
          if (more != null)
            Container(
              color: Colors.black.withValues(alpha: 0.45),
              alignment: Alignment.center,
              child: Text(
                more,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else if (u.error != null)
            Container(
              color: Colors.black.withValues(alpha: 0.5),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Retry',
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: Colors.white,
                    ),
                    onPressed: () =>
                        ref.read(uploadQueueProvider.notifier).retry(u.id),
                  ),
                  IconButton(
                    tooltip: 'Discard',
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () =>
                        ref.read(uploadQueueProvider.notifier).cancel(u.id),
                  ),
                ],
              ),
            )
          else if (!u.done)
            Container(
              color: Colors.black.withValues(alpha: 0.28),
              alignment: Alignment.center,
              child: Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                ),
                child: CircularProgressIndicator(
                  value: u.progress <= 0 ? null : u.progress,
                  strokeWidth: 2.6,
                  color: Colors.white,
                  backgroundColor: Colors.white24,
                ),
              ),
            ),
        ],
      );
    }

    final label = failed > 0
        ? '$failed not sent'
        : uploads.length == 1
        ? 'Sending'
        : 'Sending ${math.min(sent + 1, uploads.length)} of ${uploads.length}';
    return Padding(
      padding: const EdgeInsets.only(left: 48, right: 8, top: 2, bottom: 2),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: width + 6,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                children: [
                  AlbumGrid(count: uploads.length, width: width, cell: cell),
                  Positioned(
                    right: 8,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            failed > 0
                                ? Icons.error_outline_rounded
                                : Icons.schedule_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (caption != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                  child: Text(
                    caption,
                    style: TextStyle(
                      color: _bubbleFg(context, true),
                      fontSize: 15.5,
                      height: 1.3,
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

/// A photo straight from the file, or a video's first frame (made once).
class _LocalThumb extends StatelessWidget {
  const _LocalThumb({
    required this.file,
    required this.isVideo,
    required this.width,
    required this.height,
  });
  final File file;
  final bool isVideo;
  final double width, height;
  static final _frames = <String, Future<Uint8List?>>{};
  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    if (!isVideo) {
      return Image.file(
        file,
        fit: BoxFit.cover,
        cacheWidth: (width * dpr).round(),
        gaplessPlayback: true,
      );
    }
    final frame = _frames.putIfAbsent(
      file.path,
      () => VideoEdit.thumbnails(
        file.path,
        count: 1,
        height: 360,
      ).then((l) => l.firstOrNull).catchError((_) => null),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        FutureBuilder<Uint8List?>(
          future: frame,
          builder: (_, snap) => snap.data == null
              ? const ColoredBox(color: Color(0xFF1F2633))
              : Image.memory(
                  snap.data!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
        ),
        const Positioned(
          left: 6,
          bottom: 6,
          child: Icon(Icons.videocam_rounded, color: Colors.white, size: 18),
        ),
      ],
    );
  }
}
