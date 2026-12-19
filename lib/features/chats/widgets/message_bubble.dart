import 'dart:async';
import 'dart:math' as math;

import 'package:chat_bubbles/chat_bubbles.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/media_thumbnail.dart';
import '../../calls/providers/call_controller.dart';
import '../../media/screens/media_viewer_screen.dart';
import '../../media/widgets/storage_image.dart';
import '../../../core/widgets/avatar.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';
import '../providers/voice_playback.dart';
import 'composer.dart' show composerProvider;
import 'delivery_ticks.dart';
import 'voice_note.dart' show VoicePlayback, WaveformPainter;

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
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(Radii.bubble),
      topRight: const Radius.circular(Radii.bubble),
      bottomLeft: Radius.circular(isMine ? Radii.bubble : 5),
      bottomRight: Radius.circular(isMine ? 5 : Radii.bubble),
    );
    return Padding(
      padding: EdgeInsets.only(left: isMine ? 56 : 8, right: isMine ? 8 : 56, top: 2, bottom: 2),
      child: Align(
        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: Material(
            color: color,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: padding,
                child: senderUid == null
                    ? child
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Padding(padding: const EdgeInsets.only(left: 2, bottom: 2), child: SenderLine(uid: senderUid!)),
                        child,
                      ]),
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
    final saved = ref.watch(savedNameProvider(uid));
    final profile = ref.watch(userProfileProvider(uid)).value;
    final colour = _senderColour(uid);
    final name = saved?.isNotEmpty == true ? saved! : '~ ${profile?.displayName.trim().isNotEmpty == true ? profile!.displayName.trim() : (profile?.phoneNumber ?? '')}';
    final phone = saved?.isNotEmpty == true || profile?.displayName.trim().isEmpty != false ? null : profile?.phoneNumber;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(
        child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: colour, fontWeight: FontWeight.w700, fontSize: 13.5)),
      ),
      if (phone != null) ...[
        const SizedBox(width: 14),
        Text(phone, maxLines: 1, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5)),
      ],
    ]);
  }
}

class _SenderAvatar extends ConsumerWidget {
  const _SenderAvatar({required this.uid});
  final String uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider(uid)).value;
    return Avatar(name: ref.watch(displayNameProvider(uid)), photoPath: profile?.photoPath, size: 30);
  }
}

/// "edited 17:12 ✓✓" in the bubble's bottom-right corner.
class _Meta extends StatelessWidget {
  const _Meta({required this.ts, required this.edited, required this.isMine, required this.delivery, required this.color, required this.onDark});
  final String ts;
  final bool edited;
  final bool isMine;
  final MessageDeliveryState delivery;
  final Color color;
  final bool onDark;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        if (edited) Text('edited  ', style: TextStyle(fontSize: 11, color: color, fontStyle: FontStyle.italic)),
        Text(ts, style: TextStyle(fontSize: 11, color: color)),
        if (isMine) ...[const SizedBox(width: 3), DeliveryTicks(delivery, size: 15, onDark: onDark)],
      ]);
}

/// Message text with the time tucked after the last line (WhatsApp): a
/// blank space the size of the meta row ends the text, and the meta sits in
/// the bottom-right corner over it. Long text wraps above it naturally.
class _TextWithMeta extends StatelessWidget {
  const _TextWithMeta({required this.text, required this.style, required this.meta, required this.metaWidth});
  final String text;
  final TextStyle style;
  final Widget meta;
  final double metaWidth;

  @override
  Widget build(BuildContext context) => Stack(children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text.rich(TextSpan(text: text, style: style, children: [
            WidgetSpan(child: SizedBox(width: metaWidth + 8, height: 12)),
          ])),
        ),
        Positioned(right: 0, bottom: 0, child: meta),
      ]);
}

double _metaWidth(String ts, {required bool edited, required bool isMine}) =>
    ts.length * 6.6 + (edited ? 42 : 0) + (isMine ? 19 : 0);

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
  if (isMine) {
    return dark
        ? Color.lerp(brand.primary, brand.accent, 0.45)!
        : Color.alphaBlend(brand.accent.withValues(alpha: 0.22), Colors.white);
  }
  return dark ? AppColors.bubbleIncomingDark : AppColors.bubbleIncoming;
}

Color _bubbleFg(BuildContext context, bool isMine) {
  final onBrand = isMine && Theme.of(context).brightness == Brightness.dark;
  return onBrand ? Colors.white : Theme.of(context).colorScheme.onSurface;
}

Color _bubbleMeta(BuildContext context, bool isMine) {
  final onBrand = isMine && Theme.of(context).brightness == Brightness.dark;
  return onBrand
      ? Colors.white70
      : Theme.of(context).colorScheme.onSurfaceVariant;
}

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
  });

  final ChatMessage message;
  final bool isMine;
  final List<String> otherMembers;
  final bool showSender;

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
    final delivery = m.deliveryState(otherMembers);

    // System notices and call records stay centred — no bubble, no swipe.
    if (m.isSystem) return _SystemNotice(text: m.text ?? '');
    if (m.type == MessageType.call) {
      return _CallRecord(message: m, isMine: isMine);
    }

    final bg = _bubbleBg(context, isMine, brand);
    final fg = _bubbleFg(context, isMine);
    final meta = _bubbleMeta(context, isMine);
    final ts = timeOfDay(m.createdAt ?? DateTime.now());

    // ── Core bubble (text / reply / voice / rich) ──────────────────────────
    Widget bubble = _buildCore(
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
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: bubble,
          ),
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
      bubble = Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 3),
          child: SizedBox(width: 30, height: 30, child: lastInRun ? _SenderAvatar(uid: m.senderId) : null),
        ),
        Expanded(child: bubble),
      ]);
    }

    // ── Swipe to reply (SwipeableBubble) ────────────────────────────────────
    return SwipeableBubble(
      // Outgoing: swipe left to reply; incoming: swipe right to reply.
      onSwipeRight: isMine
          ? null
          : () => ref.read(composerProvider(m.chatId).notifier).reply(m),
      onSwipeLeft: isMine
          ? () => ref.read(composerProvider(m.chatId).notifier).reply(m)
          : null,
      swipeThreshold: 60.0,
      enableHaptics: true,
      rightActionColor: brand.primary.withValues(alpha: 0.15),
      leftActionColor: brand.primary.withValues(alpha: 0.15),
      rightActionIcon: const Icon(Ionicons.arrowUndoOutline, color: Colors.white),
      leftActionIcon: const Icon(Ionicons.arrowUndoOutline, color: Colors.white),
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
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Ionicons.banOutline, size: 16, color: meta),
          const SizedBox(width: 6),
          Flexible(
            child: _TextWithMeta(
              text: isMine ? 'You deleted this message' : 'This message was deleted',
              style: TextStyle(color: meta, fontStyle: FontStyle.italic, fontSize: 15),
              metaWidth: _metaWidth(ts, edited: false, isMine: false),
              meta: Text(ts, style: TextStyle(fontSize: 11, color: meta)),
            ),
          ),
        ]),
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

// ─── BubbleSpecialThree — plain text ──────────────────────────────────────────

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

  @override
  Widget build(BuildContext context) {
    final onDark = isMine && Theme.of(context).brightness == Brightness.dark;
    return BubbleShell(
      isMine: isMine,
      color: bg,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (sender != null)
          Padding(padding: const EdgeInsets.only(bottom: 2), child: SenderLine(uid: message.senderId)),
        _TextWithMeta(
          text: message.text ?? '',
          style: TextStyle(color: fg, fontSize: 16, height: 1.3),
          metaWidth: _metaWidth(ts, edited: message.edited, isMine: isMine),
          meta: _Meta(ts: ts, edited: message.edited, isMine: isMine, delivery: delivery, color: meta, onDark: onDark),
        ),
      ]),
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

    final onDark = isMine && dark;
    final quoteBorder = reply.senderId == me ? const Color(0xFF53BDEB) : _senderColour(reply.senderId);
    return BubbleShell(
      isMine: isMine,
      color: bg,
      senderUid: senderUid,
      padding: const EdgeInsets.fromLTRB(5, 5, 10, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        // Quoted message: tap to jump to it.
        GestureDetector(
          onTap: reply.messageId.isNotEmpty ? () => onReplyTap?.call(reply.messageId) : null,
          child: Container(
            decoration: BoxDecoration(color: replyBg, borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: IntrinsicHeight(
              child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(width: 4, color: quoteBorder),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(9, 6, 10, 7),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(senderName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: quoteBorder, fontWeight: FontWeight.w700, fontSize: 13.5)),
                      const SizedBox(height: 2),
                      Text(preview, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: 0.75), fontSize: 13.5)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(5, 6, 0, 0),
          child: _TextWithMeta(
            text: message.text ?? '',
            style: TextStyle(color: fg, fontSize: 16, height: 1.3),
            metaWidth: _metaWidth(ts, edited: message.edited, isMine: isMine),
            meta: _Meta(ts: ts, edited: message.edited, isMine: isMine, delivery: delivery, color: meta, onDark: onDark),
          ),
        ),
      ]),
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
  bool get _isCurrent => ref.read(voicePlaybackProvider.notifier).isCurrent(_id);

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
      ..add(_player.positionStream.listen((p) {
        if (mounted && _isCurrent) setState(() => _position = p);
      }))
      ..add(_player.durationStream.listen((d) {
        if (mounted && _isCurrent && d != null) setState(() => _loadedLength = d);
      }));
    // Back to the start once the player moves on (next note, ✕, finished).
    ref.listenManual(voicePlaybackProvider.select((s) => s.current?.id == _id), (was, now) {
      if ((was ?? false) && !now && mounted) setState(() => _position = Duration.zero);
    });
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
      await c.play(widget.message, from: !_isCurrent && _position > Duration.zero ? _position : null);
    } catch (_) {
      if (mounted) showSnack(context, 'Voice message could not be played', error: true);
    }
  }

  void _seekTo(double ratio) {
    final total = _length;
    if (total == Duration.zero) return;
    final to = Duration(milliseconds: (ratio.clamp(0.0, 1.0) * total.inMilliseconds).round());
    setState(() => _position = to);
    if (_isCurrent) ref.read(voicePlaybackProvider.notifier).seek(to);
  }

  /// Recorded levels resampled to [count] bars (peak per bucket), so long
  /// notes do not turn into a solid block.
  static List<double> _resample(List<double> raw, int count) {
    if (raw.isEmpty) {
      return List<double>.generate(count, (i) => 0.25 + 0.55 * math.sin(i * 0.65).abs());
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

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final playing = ref.watch(voicePlaybackProvider.select((s) => s.playing && s.current?.id == _id));
    final loading = ref.watch(voicePlaybackProvider.select((s) => s.loadingId == _id));
    final dark = Theme.of(context).brightness == Brightness.dark;
    final onDark = w.isMine && dark;
    final accent = onDark ? Colors.white : Theme.of(context).colorScheme.primary;
    final bars = _resample(w.message.media?.waveform ?? const [], 38);
    final shown = playing || _position > Duration.zero ? _position : _length;
    final width = math.min(268.0, MediaQuery.sizeOf(context).width * 0.70);

    return BubbleShell(
      isMine: w.isMine,
      color: w.bg,
      padding: const EdgeInsets.fromLTRB(6, 6, 10, 5),
      child: SizedBox(
        width: width,
        child: Row(children: [
          // Play / pause.
          Semantics(
            button: true,
            label: playing ? 'Pause voice message' : 'Play voice message',
            child: GestureDetector(
              onTap: loading ? null : () => _toggle(playing),
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: accent.withValues(alpha: 0.16), shape: BoxShape.circle),
                child: loading
                    ? Padding(
                        padding: const EdgeInsets.all(11),
                        child: CircularProgressIndicator(strokeWidth: 2, color: accent),
                      )
                    : Icon(playing ? Ionicons.pause : Ionicons.play, color: accent, size: 22),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              // Waveform: tap or drag to seek.
              LayoutBuilder(builder: (_, box) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => _seekTo(d.localPosition.dx / box.maxWidth),
                    onHorizontalDragUpdate: (d) => _seekTo(d.localPosition.dx / box.maxWidth),
                    child: SizedBox(
                      height: 30,
                      width: box.maxWidth,
                      child: CustomPaint(painter: WaveformPainter(bars, _progress, accent)),
                    ),
                  )),
              const SizedBox(height: 3),
              Row(children: [
                Text(durationLabel(shown), style: TextStyle(fontSize: 11.5, color: w.meta)),
                const Spacer(),
                _Meta(ts: w.ts, edited: false, isMine: w.isMine, delivery: w.delivery, color: w.meta, onDark: onDark),
              ]),
            ]),
          ),
        ]),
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
    final mediaOnly =
        (m.type == MessageType.image || m.type == MessageType.video) &&
        (m.text == null || m.text!.isEmpty);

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
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(Radii.bubble),
                topRight: const Radius.circular(Radii.bubble),
                bottomLeft: Radius.circular(isMine ? Radii.bubble : 4),
                bottomRight: Radius.circular(isMine ? 4 : Radii.bubble),
              ),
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
                Padding(padding: const EdgeInsets.only(bottom: 2), child: SenderLine(uid: m.senderId)),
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
              if (m.statusReply != null)
                _StatusQuote(status: m.statusReply!, onDark: isMine && dark),
              _richBody(context, ref, m),
              Gap.h4,
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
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
                    DeliveryTicks(delivery, size: 15, onDark: isMine && dark),
                  ],
                ],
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
        onOpen: (link) => launchUrl(
          Uri.parse(link.url),
          mode: LaunchMode.externalApplication,
        ),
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
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MediaViewerScreen(
                    path: media.path,
                    isVideo: isVideo,
                    caption: m.text,
                  ),
                ),
              ),
              child: MediaThumbnail(
                path: media.path,
                thumbPath: media.thumbPath,
                isVideo: isVideo,
                durationMs: media.durationMs,
                width: 240,
                height: 240,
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
        return _PollView(message: m, fg: fg, meta: meta);

      case MessageType.catalog:
        return _CatalogCard(
          item: m.catalogItem ?? const {},
          fg: fg,
          meta: meta,
        );

      case MessageType.order:
        return _OrderCard(order: m.order ?? const {}, fg: fg, meta: meta);

      case MessageType.meeting:
        return _MeetingCard(meeting: m.meeting ?? const {}, fg: fg, meta: meta);

      case MessageType.location:
        final loc = m.location ?? const {};
        return InkWell(
          onTap: () => launchUrl(
            Uri.parse('https://maps.google.com/?q=${loc['lat']},${loc['lng']}'),
            mode: LaunchMode.externalApplication,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Ionicons.location, color: fg),
              Gap.w8,
              Flexible(
                child: Text(
                  (loc['name'] as String?) ?? 'Shared location',
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        );

      case MessageType.text:
      default:
        return caption ??
            Linkify(
              text: m.text ?? '',
              style: textStyle,
              linkStyle: linkStyle,
              onOpen: (link) => launchUrl(
                Uri.parse(link.url),
                mode: LaunchMode.externalApplication,
              ),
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
    final onThisCall = active != null &&
        active.live &&
        (active.callId == call['callId'] || active.otherUid == message.senderId);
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
    final iconColour = bad ? AppColors.danger : (onThisCall ? const Color(0xFF25D366) : fg);

    return BubbleShell(
      isMine: isMine,
      color: bg,
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 6),
      onTap: onThisCall ? () => ref.read(callControllerProvider.notifier).reopen() : null,
      child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.18), shape: BoxShape.circle),
          child: Icon(icon, size: 20, color: iconColour),
        ),
        Gap.w12,
        Flexible(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w700)),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: 0.72), fontSize: 14)),
            ]),
          ),
        ),
        const SizedBox(width: 18),
        Text(timeOfDay(message.createdAt), style: TextStyle(color: fg.withValues(alpha: 0.6), fontSize: 11)),
      ]),
    );
  }
}

class _StatusQuote extends ConsumerWidget {
  const _StatusQuote({required this.status, required this.onDark});
  final Map<String, dynamic> status;
  final bool onDark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fg = onDark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final ownerId = status['ownerId'] as String?;
    final statusId = status['statusId'] as String?;
    final type = status['type'] as String?;
    final mediaPath = status['mediaPath'] as String?;
    final caption = status['caption'] as String?;
    final text = status['text'] as String?;
    
    // Determine what to show as preview text
    String previewText;
    if (caption != null && caption.isNotEmpty) {
      previewText = caption;
    } else if (text != null && text.isNotEmpty) {
      previewText = text;
    } else {
      previewText = switch (type) {
        'image' => '📷 Photo',
        'video' => '🎥 Video',
        'voice' => '🎤 Voice status',
        _ => 'Status',
      };
    }
    
    return GestureDetector(
      onTap: ownerId != null && statusId != null
          ? () => context.push(Routes.statusViewer(ownerId, startStatusId: statusId))
          : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: fg.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Show thumbnail for image/video statuses
            if (mediaPath != null && (type == 'image' || type == 'video'))
              Container(
                margin: const EdgeInsets.only(right: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: StorageImage(
                      mediaPath,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              )
            else
              Icon(Ionicons.albumsOutline, size: 16, color: fg),
            if (mediaPath == null || type == 'text' || type == 'voice')
              Gap.w8,
            Flexible(
              child: Text(
                'Status · $previewText',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: fg, fontSize: 13),
              ),
            ),
            if (ownerId != null && statusId != null) ...[
              Gap.w4,
              Icon(Icons.chevron_right_rounded, size: 14, color: fg.withValues(alpha: 0.5)),
            ],
          ],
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
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done && mounted) {
        showSnack(context, 'No app on this phone can open this file');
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

class _PollView extends ConsumerWidget {
  const _PollView({
    required this.message,
    required this.fg,
    required this.meta,
  });
  final ChatMessage message;
  final Color fg;
  final Color meta;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final poll = message.poll;
    if (poll == null) return const SizedBox.shrink();
    final me = ref.watch(currentUidProvider) ?? '';
    final votes =
        ref
            .watch(
              pollVotesProvider((
                chatId: message.chatId,
                messageId: message.id,
              )),
            )
            .value ??
        const {};
    final counts = <String, int>{for (final o in poll.options) o.id: 0};
    for (final list in votes.values) {
      for (final id in list) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    final voters = votes.length;
    final mine = votes[me] ?? const <String>[];
    return SizedBox(
      width: 250,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Ionicons.statsChartOutline, color: fg, size: 18),
              Gap.w8,
              Expanded(
                child: Text(
                  poll.question,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 15.5,
                  ),
                ),
              ),
            ],
          ),
          Text(
            poll.multiple ? 'Select one or more' : 'Select one',
            style: TextStyle(color: meta, fontSize: 12),
          ),
          Gap.h8,
          for (final o in poll.options)
            InkWell(
              onTap: () {
                final next = poll.multiple
                    ? (mine.contains(o.id)
                          ? (List<String>.from(mine)..remove(o.id))
                          : [...mine, o.id])
                    : (mine.contains(o.id) ? <String>[] : [o.id]);
                ref
                    .read(chatRepositoryProvider)
                    .vote(message.chatId, message.id, me, next);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          mine.contains(o.id)
                              ? Ionicons.checkmarkCircle
                              : Ionicons.ellipseOutline,
                          size: 20,
                          color: fg,
                        ),
                        Gap.w8,
                        Expanded(
                          child: Text(o.text, style: TextStyle(color: fg)),
                        ),
                        Text(
                          '${counts[o.id] ?? 0}',
                          style: TextStyle(color: meta),
                        ),
                      ],
                    ),
                    Gap.h4,
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: voters == 0 ? 0 : (counts[o.id] ?? 0) / voters,
                        minHeight: 5,
                        color: fg,
                        backgroundColor: fg.withValues(alpha: 0.15),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Gap.h4,
          Text(
            '$voters ${voters == 1 ? 'vote' : 'votes'}',
            style: TextStyle(color: meta, fontSize: 12),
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
    final items =
        (order['items'] as List?)?.whereType().toList() ?? const [];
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

class _MeetingCard extends StatelessWidget {
  const _MeetingCard({
    required this.meeting,
    required this.fg,
    required this.meta,
  });
  final Map<String, dynamic> meeting;
  final Color fg;
  final Color meta;

  @override
  Widget build(BuildContext context) {
    final starts = meeting['startsAt'] is num
        ? DateTime.fromMillisecondsSinceEpoch(
            (meeting['startsAt'] as num).toInt(),
          )
        : null;
    final id = meeting['meetingId'] as String?;
    return SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Ionicons.calendar, color: fg),
              Gap.w8,
              Expanded(
                child: Text(
                  meeting['title'] as String? ?? 'Meeting',
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          if (starts != null)
            Text(
              '${daySeparator(starts)} at ${timeOfDay(starts)}',
              style: TextStyle(color: meta),
            ),
          if (meeting['type'] == 'in-person' && meeting['location'] is Map)
            Text(
              (meeting['location'] as Map)['name'] as String? ?? '',
              style: TextStyle(color: meta),
            ),
          if (id != null && meeting['type'] != 'in-person')
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: fg),
                onPressed: () => context.push(Routes.meeting(id)),
                child: const Text('Join'),
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Reaction sheet ────────────────────────────────────────────────────────────

Future<void> showReactionDetails(
  BuildContext context,
  WidgetRef ref,
  ChatMessage m,
) => showModalBottomSheet<void>(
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

// ─── Poll votes provider ───────────────────────────────────────────────────────

final pollVotesProvider =
    StreamProvider.family<
      Map<String, List<String>>,
      ({String chatId, String messageId})
    >(
      (ref, key) => ref
          .watch(chatRepositoryProvider)
          .watchVotes(key.chatId, key.messageId),
    );