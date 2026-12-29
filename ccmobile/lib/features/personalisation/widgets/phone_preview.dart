import 'package:material_ui/material_ui.dart';
import '../../../core/theme/accent_palettes.dart';
import '../domain/chat_background.dart';
import '../domain/chat_style.dart';
import 'chat_background_view.dart';

/// A small phone frame showing a chat with the given look, so changes can be
/// judged before they are saved. Colours come from the ambient [Theme], so
/// wrap it in a Theme built for the palette being previewed.
class PhonePreview extends StatelessWidget {
  const PhonePreview({super.key, this.style = ChatStyle.standard, this.background, this.dim = 0, this.height = 300, this.title = 'Thandi'});
  final ChatStyle style;
  final BackgroundPreset? background;
  final double dim;
  final double height;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Center(
      child: Container(
        height: height,
        width: height * 0.56,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF2A2F3A) : const Color(0xFF1B1F27),
          borderRadius: BorderRadius.circular(26),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(21),
          child: ChatStyleScope(
            style: style,
            child: ColoredBox(
              color: theme.scaffoldBackgroundColor,
              child: Column(
                children: [
                  Container(
                    height: 38,
                    color: dark ? scheme.surface : scheme.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        CircleAvatar(radius: 9, backgroundColor: Colors.white.withValues(alpha: 0.85)),
                        const SizedBox(width: 6),
                        Text(title, style: TextStyle(color: dark ? scheme.onSurface : scheme.onPrimary, fontSize: 11, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (background != null)
                          ChatBackgroundView(preset: background!, dim: dim)
                        else
                          ColoredBox(color: dark ? const Color(0xFF0B141B) : Color.alphaBlend(scheme.primary.withValues(alpha: 0.06), const Color(0xFFF4F1EA))),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              _PreviewBubble(text: 'Are we still on for lunch?', mine: false, style: style),
                              _PreviewBubble(text: 'Yes! See you at 12:30', mine: true, style: style),
                              _PreviewBubble(text: 'I will bring the photos', mine: true, style: style),
                              _PreviewBubble(text: 'Perfect', mine: false, style: style),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    height: 30,
                    color: scheme.surface,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)),
                      child: const SizedBox.expand(),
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

class _PreviewBubble extends StatelessWidget {
  const _PreviewBubble({required this.text, required this.mine, required this.style});
  final String text;
  final bool mine;
  final ChatStyle style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final brand = theme.extension<BrandColors>();
    final primary = brand?.primary ?? theme.colorScheme.primary;
    final accent = brand?.accent ?? theme.colorScheme.secondary;
    Color fill;
    Gradient? gradient;
    Color fg;
    if (mine) {
      if (style.outgoing != null) {
        fill = bubbleBase(style, dark, Colors.transparent);
        gradient = style.outgoingGradient(dark);
        fg = autoTextOn(fill);
      } else {
        fill = dark ? Color.lerp(primary, accent, 0.45)! : Color.alphaBlend(accent.withValues(alpha: 0.22), Colors.white);
        fg = dark ? Colors.white : theme.colorScheme.onSurface;
      }
    } else {
      fill = style.incomingFill(dark, accent);
      fg = theme.colorScheme.onSurface;
    }
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: fill,
          gradient: gradient,
          borderRadius: style.radius(mine) * 0.6,
          border: !mine && style.incoming == IncomingBubble.outlined ? Border.all(color: theme.colorScheme.outline) : null,
        ),
        child: Text(text, style: TextStyle(color: fg, fontSize: 9.5 * style.textScale)),
      ),
    );
  }
}
