import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../domain/chat_background.dart';

/// Static pattern wallpaper: a flat base with a faint repeated motif.
class PatternPainter extends CustomPainter {
  PatternPainter(this.kind, this.base, this.ink);
  final PatternKind kind;
  final Color base;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    final p = Paint()
      ..color = ink.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final fill = Paint()..color = ink.withValues(alpha: 0.14);
    switch (kind) {
      case PatternKind.dots:
        for (var y = 12.0; y < size.height; y += 28) {
          for (var x = (y ~/ 28).isEven ? 12.0 : 26.0; x < size.width; x += 28) {
            canvas.drawCircle(Offset(x, y), 2.2, fill);
          }
        }
      case PatternKind.grid:
        for (var x = 0.0; x < size.width; x += 36) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
        }
        for (var y = 0.0; y < size.height; y += 36) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
        }
      case PatternKind.diamonds:
        for (var y = 0.0; y < size.height + 40; y += 40) {
          for (var x = (y ~/ 40).isEven ? 0.0 : 20.0; x < size.width + 40; x += 40) {
            canvas.drawPath(
              Path()
                ..moveTo(x, y - 9)
                ..lineTo(x + 9, y)
                ..lineTo(x, y + 9)
                ..lineTo(x - 9, y)
                ..close(),
              p,
            );
          }
        }
      case PatternKind.waves:
        for (var y = 10.0; y < size.height + 20; y += 26) {
          final path = Path()..moveTo(0, y);
          for (var x = 0.0; x < size.width; x += 24) {
            path.relativeQuadraticBezierTo(6, -7, 12, 0);
            path.relativeQuadraticBezierTo(6, 7, 12, 0);
          }
          canvas.drawPath(path, p);
        }
    }
  }

  @override
  bool shouldRepaint(PatternPainter old) => old.kind != kind || old.base != base || old.ink != ink;
}

/// Animated wallpaper frame at [t] (0..1, repeating). Cheap: a handful of
/// shapes per frame, no per-pixel work.
class AnimatedBackgroundPainter extends CustomPainter {
  AnimatedBackgroundPainter(this.preset, this.t) : super(repaint: null);
  final BackgroundPreset preset;
  final double t;

  static const _tau = math.pi * 2;

  @override
  void paint(Canvas canvas, Size size) {
    final c = preset.colors;
    final rect = Offset.zero & size;
    switch (preset.animated!) {
      case AnimatedKind.aurora:
        canvas.drawRect(rect, Paint()..color = c[0]);
        for (var i = 0; i < 3; i++) {
          final phase = t * _tau + i * 2.1;
          final center = Offset(
            size.width * (0.5 + 0.35 * math.sin(phase)),
            size.height * (0.25 + 0.22 * i + 0.1 * math.cos(phase * 1.3)),
          );
          final color = c[1 + i % 2];
          canvas.drawCircle(
            center,
            size.shortestSide * 0.75,
            Paint()..shader = RadialGradient(colors: [color.withValues(alpha: 0.34), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: center, radius: size.shortestSide * 0.75)),
          );
        }
      case AnimatedKind.bubbles:
        canvas.drawRect(rect, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c[0], Color.lerp(c[0], c[1], 0.35)!]).createShader(rect));
        final rnd = math.Random(11);
        for (var i = 0; i < 18; i++) {
          final speed = 0.5 + rnd.nextDouble() * 0.5;
          final r = 6 + rnd.nextDouble() * 18;
          final x0 = rnd.nextDouble() * size.width;
          final y = size.height + r - ((t * speed + rnd.nextDouble()) % 1) * (size.height + 2 * r);
          final x = x0 + math.sin(t * _tau + i) * 10;
          canvas.drawCircle(Offset(x, y), r, Paint()..color = c[1].withValues(alpha: 0.12));
          canvas.drawCircle(Offset(x, y), r, Paint()..color = Colors.white.withValues(alpha: 0.35)..style = PaintingStyle.stroke..strokeWidth = 1);
        }
      case AnimatedKind.stars:
        canvas.drawRect(rect, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c[0], const Color(0xFF14204A)]).createShader(rect));
        final rnd = math.Random(5);
        for (var i = 0; i < 70; i++) {
          final x = rnd.nextDouble() * size.width;
          final y = rnd.nextDouble() * size.height;
          final tw = 0.5 + 0.5 * math.sin(t * _tau * (1 + i % 3) + i);
          canvas.drawCircle(Offset(x, y), 0.6 + rnd.nextDouble() * 1.2, Paint()..color = c[1].withValues(alpha: 0.2 + 0.6 * tw));
        }
      case AnimatedKind.waves:
        canvas.drawRect(rect, Paint()..color = c[0]);
        for (var layer = 0; layer < 3; layer++) {
          final base = size.height * (0.62 + layer * 0.12);
          final path = Path()..moveTo(0, size.height);
          for (var x = 0.0; x <= size.width; x += 8) {
            final y = base + math.sin(x / size.width * _tau * (1 + layer * 0.5) + t * _tau * (layer.isEven ? 1 : -1)) * (10 + layer * 4);
            path.lineTo(x, y);
          }
          path.lineTo(size.width, size.height);
          path.close();
          canvas.drawPath(path, Paint()..color = c[1].withValues(alpha: 0.12 + layer * 0.07));
        }
    }
  }

  @override
  bool shouldRepaint(AnimatedBackgroundPainter old) => old.t != t || old.preset != preset;
}
