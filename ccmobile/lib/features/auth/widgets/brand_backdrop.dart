import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The brand's navy gradient with three soft lights drifting on slow loops
/// (RN WelcomeScreen blobs). Shared by Welcome and Quick sign-in.
class BrandBackdrop extends StatefulWidget {
  const BrandBackdrop({super.key, this.accent = const Color(0xFF3E92CC)});

  final Color accent;

  @override
  State<BrandBackdrop> createState() => _BrandBackdropState();
}

class _BrandBackdropState extends State<BrandBackdrop> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(seconds: 14))..repeat();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _t,
        builder: (_, _) => CustomPaint(painter: _AmbientPainter(_t.value, widget.accent, dark), size: Size.infinite),
      ),
    );
  }
}

class _AmbientPainter extends CustomPainter {
  _AmbientPainter(this.t, this.accent, this.dark);

  final double t;
  final Color accent;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF030B18), Color(0xFF071A44), Color(0xFF0A2463)]
              : const [Color(0xFF061730), Color(0xFF0A2463), Color(0xFF0E3A7D)],
        ).createShader(rect),
    );
    void blob(double phase, double x, double y, double r, Color c) {
      final a = 2 * math.pi * (t + phase);
      final center = Offset(size.width * (x + 0.06 * math.sin(a)), size.height * (y + 0.04 * math.cos(a)));
      canvas.drawCircle(
        center,
        r,
        Paint()..shader = RadialGradient(colors: [c, c.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }

    blob(0, 0.15, 0.1, size.width * 0.7, accent.withValues(alpha: 0.28));
    blob(0.33, 0.9, 0.35, size.width * 0.55, const Color(0xFFA78BFA).withValues(alpha: 0.18));
    blob(0.66, 0.3, 0.85, size.width * 0.65, const Color(0xFF38BDF8).withValues(alpha: 0.14));
  }

  @override
  bool shouldRepaint(_AmbientPainter old) => old.t != t || old.dark != dark;
}

/// Shrinks slightly while pressed and springs back on release.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child});

  final Widget child;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => setState(() => _down = true),
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: Duration(milliseconds: _down ? 90 : 320),
          curve: _down ? Curves.easeOut : Curves.elasticOut,
          child: widget.child,
        ),
      );
}
