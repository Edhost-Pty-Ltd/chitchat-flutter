import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../domain/sticker_packs.dart';

/// A built-in pack sticker drawn with a [CustomPainter].
class PackStickerView extends StatelessWidget {
  const PackStickerView({super.key, required this.pack, required this.id, this.size = 160});
  final String pack;
  final String id;
  final double size;

  @override
  Widget build(BuildContext context) {
    final known = StickerPack.find(pack, id);
    return Semantics(
      label: known?.name ?? 'Sticker',
      image: true,
      child: SizedBox(
        width: size,
        height: size,
        child: known == null
            ? Center(child: Icon(Icons.broken_image_outlined, size: size * 0.3, color: Theme.of(context).colorScheme.outline))
            : RepaintBoundary(child: CustomPaint(painter: PackStickerPainter(pack, id))),
      ),
    );
  }
}

class PackStickerPainter extends CustomPainter {
  PackStickerPainter(this.pack, this.id);
  final String pack;
  final String id;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    canvas.scale(s / 100);
    switch (pack) {
      case 'faces':
        _face(canvas);
      case 'shapes':
        _shape(canvas);
      case 'words':
        _word(canvas);
    }
  }

  // ── Faces (100 x 100 canvas) ────────────────────────────────────────────
  static const _ink = Color(0xFF3B2A1A);

  void _face(Canvas c) {
    final colours = switch (id) {
      'angry' => const [Color(0xFFFF8A65), Color(0xFFE64A19)],
      'sad' => const [Color(0xFFB3E5FC), Color(0xFF4FC3F7)],
      'sleepy' => const [Color(0xFFD1C4E9), Color(0xFF9575CD)],
      _ => const [Color(0xFFFFE082), Color(0xFFFFB300)],
    };
    const centre = Offset(50, 50);
    c.drawCircle(centre.translate(0, 2), 44, Paint()..color = Colors.black.withValues(alpha: 0.12));
    c.drawCircle(
      centre,
      44,
      Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.4), colors: colours).createShader(Rect.fromCircle(center: centre, radius: 44)),
    );
    final line = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = _ink;
    void eyes({double dy = 0, double r = 4.8}) {
      c.drawCircle(Offset(35, 42 + dy), r, fill);
      c.drawCircle(Offset(65, 42 + dy), r, fill);
    }

    Path smile(double depth, {double y = 62, double w = 20}) => Path()
      ..moveTo(50 - w, y)
      ..quadraticBezierTo(50, y + depth, 50 + w, y);
    switch (id) {
      case 'happy':
        eyes();
        c.drawPath(smile(22), line);
      case 'laugh':
        for (final x in [35.0, 65.0]) {
          c.drawPath(Path()..moveTo(x - 7, 44)..quadraticBezierTo(x, 34, x + 7, 44), line);
        }
        final mouth = Path()
          ..moveTo(30, 58)
          ..quadraticBezierTo(50, 58, 70, 58)
          ..quadraticBezierTo(66, 82, 50, 82)
          ..quadraticBezierTo(34, 82, 30, 58);
        c.drawPath(mouth, Paint()..color = const Color(0xFF7A1F1F));
        c.drawPath(Path()..moveTo(34, 60)..lineTo(66, 60), Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 6);
      case 'love':
        for (final x in [35.0, 65.0]) {
          _heart(c, Offset(x, 42), 7, const Color(0xFFE53935));
        }
        c.drawPath(smile(18), line);
      case 'cool':
        final glass = Paint()..color = _ink;
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(22, 34, 25, 17), const Radius.circular(7)), glass);
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(53, 34, 25, 17), const Radius.circular(7)), glass);
        c.drawLine(const Offset(47, 39), const Offset(53, 39), line);
        c.drawPath(smile(14, y: 64, w: 17), line);
      case 'wow':
        eyes(r: 5.5);
        c.drawOval(const Rect.fromLTWH(41, 58, 18, 22), fill);
      case 'sad':
        eyes();
        c.drawPath(Path()..moveTo(30, 72)..quadraticBezierTo(50, 56, 70, 72), line);
        c.drawOval(const Rect.fromLTWH(24, 50, 7, 11), Paint()..color = const Color(0xFF0288D1));
      case 'angry':
        eyes(dy: 4);
        c.drawLine(const Offset(24, 30), const Offset(42, 38), line);
        c.drawLine(const Offset(76, 30), const Offset(58, 38), line);
        c.drawPath(Path()..moveTo(32, 74)..quadraticBezierTo(50, 60, 68, 74), line);
      case 'sleepy':
        c.drawPath(Path()..moveTo(28, 44)..quadraticBezierTo(35, 50, 42, 44), line);
        c.drawPath(Path()..moveTo(58, 44)..quadraticBezierTo(65, 50, 72, 44), line);
        c.drawOval(const Rect.fromLTWH(44, 62, 12, 10), fill);
        _text(c, 'z', const Offset(78, 14), 18, const Color(0xFF5E35B1));
        _text(c, 'Z', const Offset(86, 2), 24, const Color(0xFF5E35B1));
    }
  }

  // ── Symbols ─────────────────────────────────────────────────────────────
  void _shape(Canvas c) {
    c.save();
    switch (id) {
      case 'heart':
        _heart(c, const Offset(50, 48), 40, const Color(0xFFE91E63));
      case 'star':
        final path = Path();
        for (var i = 0; i < 10; i++) {
          final r = i.isEven ? 44.0 : 19.0;
          final a = -math.pi / 2 + i * math.pi / 5;
          final p = Offset(50 + r * math.cos(a), 54 + r * math.sin(a));
          i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        }
        path.close();
        c.drawPath(path, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFEB3B), Color(0xFFFFA000)]).createShader(const Rect.fromLTWH(0, 0, 100, 100)));
        c.drawPath(path, Paint()..color = const Color(0xFFFF8F00)..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round);
      case 'bolt':
        final path = Path()
          ..moveTo(58, 6)
          ..lineTo(24, 56)
          ..lineTo(46, 56)
          ..lineTo(38, 94)
          ..lineTo(78, 40)
          ..lineTo(54, 40)
          ..close();
        c.drawPath(path, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF176), Color(0xFFFFB300)]).createShader(const Rect.fromLTWH(0, 0, 100, 100)));
        c.drawPath(path, Paint()..color = const Color(0xFFF57F17)..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round);
      case 'sparkle':
        void spark(Offset p, double r, Color col) {
          final path = Path()
            ..moveTo(p.dx, p.dy - r)
            ..quadraticBezierTo(p.dx, p.dy, p.dx + r, p.dy)
            ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r)
            ..quadraticBezierTo(p.dx, p.dy, p.dx - r, p.dy)
            ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r)
            ..close();
          c.drawPath(path, Paint()..color = col);
        }

        spark(const Offset(46, 52), 40, const Color(0xFF7C4DFF));
        spark(const Offset(78, 22), 17, const Color(0xFFFFCA28));
        spark(const Offset(80, 78), 12, const Color(0xFF26C6DA));
      case 'check':
        c.drawCircle(const Offset(50, 50), 44, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF66BB6A), Color(0xFF2E7D32)]).createShader(const Rect.fromLTWH(0, 0, 100, 100)));
        c.drawPath(Path()..moveTo(28, 52)..lineTo(44, 67)..lineTo(73, 35), Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 11..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
      case 'crown':
        final path = Path()
          ..moveTo(10, 78)
          ..lineTo(6, 30)
          ..lineTo(30, 52)
          ..lineTo(50, 18)
          ..lineTo(70, 52)
          ..lineTo(94, 30)
          ..lineTo(90, 78)
          ..close();
        c.drawPath(path, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFD54F), Color(0xFFFF8F00)]).createShader(const Rect.fromLTWH(0, 0, 100, 100)));
        c.drawPath(path, Paint()..color = const Color(0xFFE65100)..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round);
        for (final x in [30.0, 50.0, 70.0]) {
          c.drawCircle(Offset(x, 66), 5, Paint()..color = const Color(0xFFE53935));
        }
    }
    c.restore();
  }

  // ── Words ───────────────────────────────────────────────────────────────
  void _word(Canvas c) {
    final (label, a, b) = switch (id) {
      'thanks' => ('Thanks', const Color(0xFFFF8A65), const Color(0xFFE64A19)),
      'ok' => ('OK', const Color(0xFF66BB6A), const Color(0xFF2E7D32)),
      'yes' => ('Yes', const Color(0xFF42A5F5), const Color(0xFF1565C0)),
      'no' => ('No', const Color(0xFFEF5350), const Color(0xFFC62828)),
      'lol' => ('LOL', const Color(0xFFFFCA28), const Color(0xFFF57C00)),
      'hi' => ('Hi!', const Color(0xFFAB47BC), const Color(0xFF6A1B9A)),
      'bye' => ('Bye', const Color(0xFF26C6DA), const Color(0xFF00838F)),
      _ => ('Wow', const Color(0xFFEC407A), const Color(0xFFAD1457)),
    };
    final rect = RRect.fromRectAndRadius(const Rect.fromLTWH(6, 24, 88, 52), const Radius.circular(26));
    c.drawRRect(rect.shift(const Offset(0, 3)), Paint()..color = Colors.black.withValues(alpha: 0.14));
    c.drawRRect(rect, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b]).createShader(rect.outerRect));
    // Speech-bubble tail.
    c.drawPath(Path()..moveTo(26, 72)..lineTo(20, 90)..lineTo(44, 74)..close(), Paint()..color = b);
    _text(c, label, const Offset(50, 50), label.length > 5 ? 22 : 28, Colors.white, centre: true);
  }

  // ── Helpers ─────────────────────────────────────────────────────────────
  void _heart(Canvas c, Offset centre, double r, Color colour) {
    final path = Path()
      ..moveTo(centre.dx, centre.dy + r * 0.95)
      ..cubicTo(centre.dx - r * 1.5, centre.dy - r * 0.1, centre.dx - r * 0.6, centre.dy - r * 1.1, centre.dx, centre.dy - r * 0.35)
      ..cubicTo(centre.dx + r * 0.6, centre.dy - r * 1.1, centre.dx + r * 1.5, centre.dy - r * 0.1, centre.dx, centre.dy + r * 0.95)
      ..close();
    c.drawPath(path, Paint()..color = colour);
    if (r > 20) c.drawCircle(centre.translate(-r * 0.45, -r * 0.2), r * 0.12, Paint()..color = Colors.white.withValues(alpha: 0.5));
  }

  void _text(Canvas c, String t, Offset at, double size, Color colour, {bool centre = false}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: colour, fontSize: size, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, centre ? at - Offset(tp.width / 2, tp.height / 2) : at);
  }

  @override
  bool shouldRepaint(PackStickerPainter old) => old.pack != pack || old.id != id;
}
