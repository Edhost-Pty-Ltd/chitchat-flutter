import 'dart:math' as math;

import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

/// WhatsApp-style doodle wallpaper: small line icons scattered over a soft
/// background, tinted with the brand colour. Painted once and cached.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper({super.key, required this.tint, this.background, this.forceDark = false});
  final Color tint;

  /// Overrides the base colour (the call screen uses near-black).
  final Color? background;

  /// Dark doodles whatever the app theme (call screen).
  final bool forceDark;

  @override
  Widget build(BuildContext context) {
    final dark = forceDark || Theme.of(context).brightness == Brightness.dark;
    final base = background ?? (dark ? const Color(0xFF0B141B) : Color.alphaBlend(tint.withValues(alpha: 0.06), const Color(0xFFF4F1EA)));
    return RepaintBoundary(
      child: CustomPaint(
        painter: _DoodlePainter(
          background: base,
          ink: dark ? Colors.white.withValues(alpha: 0.05) : tint.withValues(alpha: 0.09),
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _DoodlePainter extends CustomPainter {
  _DoodlePainter({required this.background, required this.ink});
  final Color background;
  final Color ink;

  static const _icons = [
    Ionicons.chatbubbleOutline, Ionicons.heartOutline, Ionicons.musicalNoteOutline, Ionicons.cameraOutline,
    Ionicons.starOutline, Ionicons.cafeOutline, Ionicons.callOutline, Ionicons.happyOutline,
    Ionicons.headsetOutline, Ionicons.giftOutline, Ionicons.sunnyOutline, Ionicons.pawOutline,
    Ionicons.airplaneOutline, Ionicons.bulbOutline, Ionicons.giftOutline, Ionicons.footballOutline,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    const cell = 64.0;
    final rnd = math.Random(7);
    for (var y = -cell / 2; y < size.height + cell; y += cell) {
      final row = (y / cell).round();
      for (var x = (row.isEven ? 0.0 : cell / 2) - cell / 2; x < size.width + cell; x += cell) {
        final icon = _icons[rnd.nextInt(_icons.length)];
        final tp = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: 22 + rnd.nextDouble() * 6, color: ink),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        canvas.save();
        canvas.translate(x + rnd.nextDouble() * 14, y + rnd.nextDouble() * 14);
        canvas.rotate((rnd.nextDouble() - 0.5) * 0.9);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_DoodlePainter old) => old.background != background || old.ink != ink;
}
