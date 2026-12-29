import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/accent_palettes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';

/// A choice for the colour of the bubbles you send.
@immutable
class BubbleColor {
  const BubbleColor(this.id, this.name, this.color, this.color2);
  final String id;
  final String name;
  final Color color;

  /// Second colour when the gradient option is on.
  final Color color2;

  static const all = [
    BubbleColor('ocean', 'Ocean', Color(0xFF1D7FD1), Color(0xFF0B4F8F)),
    BubbleColor('mint', 'Mint', Color(0xFF1FA971), Color(0xFF0B6B49)),
    BubbleColor('sunset', 'Sunset', Color(0xFFF97316), Color(0xFFDB2777)),
    BubbleColor('rose', 'Rose', Color(0xFFE11D74), Color(0xFF9D174D)),
    BubbleColor('violet', 'Violet', Color(0xFF7C4DFF), Color(0xFF4C1D95)),
    BubbleColor('graphite', 'Graphite', Color(0xFF4B5563), Color(0xFF1F2937)),
    BubbleColor('gold', 'Gold', Color(0xFFF5B82E), Color(0xFFD97706)),
    BubbleColor('sky', 'Sky', Color(0xFFBFE3FF), Color(0xFF8FC9F5)),
    BubbleColor('blush', 'Blush', Color(0xFFFFD6E5), Color(0xFFFFB3CF)),
    BubbleColor('sand', 'Sand', Color(0xFFF3E6C8), Color(0xFFE5CF9C)),
  ];

  static BubbleColor? byId(String? id) {
    for (final c in all) {
      if (c.id == id) return c;
    }
    return null;
  }
}

enum IncomingBubble { classic, tinted, outlined }

enum BubbleCorners { rounded, soft, sharp }

/// How chat bubbles look. [outgoingId] null means "follow the app theme".
@immutable
class ChatStyle {
  const ChatStyle({
    this.outgoingId,
    this.gradient = false,
    this.incoming = IncomingBubble.classic,
    this.corners = BubbleCorners.rounded,
    this.textScale = 1.0,
  });

  final String? outgoingId;
  final bool gradient;
  final IncomingBubble incoming;
  final BubbleCorners corners;

  /// 0.85 to 1.35, applied to message text only.
  final double textScale;

  static const standard = ChatStyle();
  static const minScale = 0.85;
  static const maxScale = 1.35;

  BubbleColor? get outgoing => BubbleColor.byId(outgoingId);

  ChatStyle copyWith({
    Object? outgoingId = _keep,
    bool? gradient,
    IncomingBubble? incoming,
    BubbleCorners? corners,
    double? textScale,
  }) =>
      ChatStyle(
        outgoingId: identical(outgoingId, _keep) ? this.outgoingId : outgoingId as String?,
        gradient: gradient ?? this.gradient,
        incoming: incoming ?? this.incoming,
        corners: corners ?? this.corners,
        textScale: (textScale ?? this.textScale).clamp(minScale, maxScale),
      );
  static const _keep = Object();

  Map<String, dynamic> toJson() => {
        if (outgoingId != null) 'o': outgoingId,
        'g': gradient,
        'i': incoming.name,
        'c': corners.name,
        't': textScale,
      };

  factory ChatStyle.fromJson(Map<String, dynamic> j) => ChatStyle(
        outgoingId: BubbleColor.byId(j['o'] as String?)?.id,
        gradient: j['g'] == true,
        incoming: IncomingBubble.values.asNameMap()[j['i']] ?? IncomingBubble.classic,
        corners: BubbleCorners.values.asNameMap()[j['c']] ?? BubbleCorners.rounded,
        textScale: ((j['t'] as num?)?.toDouble() ?? 1.0).clamp(minScale, maxScale),
      );

  String encode() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is ChatStyle &&
      other.outgoingId == outgoingId &&
      other.gradient == gradient &&
      other.incoming == incoming &&
      other.corners == corners &&
      other.textScale == textScale;

  @override
  int get hashCode => Object.hash(outgoingId, gradient, incoming, corners, textScale);

  /// Corner radii for a bubble. The "tail" corner is the one nearest the sender.
  BorderRadius radius(bool isMine, {double tail = 5}) {
    final (big, small) = switch (corners) {
      BubbleCorners.rounded => (Radii.bubble, tail),
      BubbleCorners.soft => (12.0, 12.0),
      BubbleCorners.sharp => (4.0, 3.0),
    };
    return BorderRadius.only(
      topLeft: Radius.circular(big),
      topRight: Radius.circular(big),
      bottomLeft: Radius.circular(isMine ? big : small),
      bottomRight: Radius.circular(isMine ? small : big),
    );
  }

  /// Fill colour of an outgoing bubble, or null to keep the theme default.
  Color? outgoingFill(bool dark) {
    final c = outgoing;
    if (c == null) return null;
    // Light pastel presets are dimmed a little in dark mode.
    return dark && c.color.computeLuminance() > 0.6 ? Color.lerp(c.color, Colors.black, 0.35) : c.color;
  }

  Gradient? outgoingGradient(bool dark) {
    final c = outgoing;
    if (c == null || !gradient) return null;
    final a = outgoingFill(dark)!;
    final b = dark && c.color2.computeLuminance() > 0.6 ? Color.lerp(c.color2, Colors.black, 0.35)! : c.color2;
    return LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b]);
  }

  /// Fill for incoming bubbles. [primary] tints the "tinted" style.
  Color incomingFill(bool dark, Color primary) => switch (incoming) {
        IncomingBubble.classic => dark ? AppColors.bubbleIncomingDark : AppColors.bubbleIncoming,
        IncomingBubble.tinted => Color.alphaBlend(primary.withValues(alpha: dark ? 0.22 : 0.10), dark ? AppColors.bubbleIncomingDark : Colors.white),
        IncomingBubble.outlined => (dark ? AppColors.bubbleIncomingDark : Colors.white).withValues(alpha: 0.55),
      };
}

/// The average colour of the outgoing fill, used to pick readable text.
Color bubbleBase(ChatStyle style, bool dark, Color fallback) {
  final g = style.outgoingGradient(dark);
  if (g is LinearGradient) return Color.lerp(g.colors.first, g.colors.last, 0.5)!;
  return style.outgoingFill(dark) ?? fallback;
}

/// Text colour that stays readable on [bg] (WCAG-ish: pick the higher contrast).
Color autoTextOn(Color bg) => readableOn(bg);

/// Gives chat widgets the style for the chat on screen.
class ChatStyleScope extends InheritedWidget {
  const ChatStyleScope({super.key, required this.style, required super.child});
  final ChatStyle style;

  static ChatStyle of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ChatStyleScope>()?.style ?? ChatStyle.standard;

  @override
  bool updateShouldNotify(ChatStyleScope old) => old.style != style;
}
