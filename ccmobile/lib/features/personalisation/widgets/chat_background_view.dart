import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/data_saver/data_saver.dart';
import '../domain/chat_background.dart';
import 'background_painters.dart';

/// Draws a [BackgroundPreset]. Animated ones stop when Reduce motion or the
/// data saver is on, when the app is in the background and when the screen
/// is covered by another route (TickerMode).
class ChatBackgroundView extends ConsumerWidget {
  const ChatBackgroundView({super.key, required this.preset, this.dim = 0, this.forceStill = false});
  final BackgroundPreset preset;

  /// Black overlay 0..0.7, only applied in dark mode.
  final double dim;

  /// Previews in lists show one still frame.
  final bool forceStill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final saver = ref.watch(dataSaverProvider.select((s) => s.ultra));
    final still = forceStill || saver || MediaQuery.disableAnimationsOf(context);
    final Widget base = switch (preset.kind) {
      BackgroundKind.solid => ColoredBox(color: preset.colors.first, child: const SizedBox.expand()),
      BackgroundKind.gradient => DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: preset.colors)),
          child: const SizedBox.expand(),
        ),
      BackgroundKind.pattern => RepaintBoundary(
          child: CustomPaint(painter: PatternPainter(preset.pattern!, preset.colors[0], preset.colors[1]), size: Size.infinite),
        ),
      BackgroundKind.animated => AnimatedBackground(preset: preset, still: still),
    };
    if (!dark || dim <= 0) return base;
    return Stack(fit: StackFit.expand, children: [base, ColoredBox(color: Colors.black.withValues(alpha: dim))]);
  }
}

class AnimatedBackground extends StatefulWidget {
  const AnimatedBackground({super.key, required this.preset, this.still = false});
  final BackgroundPreset preset;
  final bool still;

  @override
  State<AnimatedBackground> createState() => _AnimatedBackgroundState();
}

class _AnimatedBackgroundState extends State<AnimatedBackground> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _loop = Duration(seconds: 24);
  // About 30 frames a second is plenty for slow ambient motion.
  static const _minFrame = Duration(milliseconds: 33);
  late final Ticker _ticker = createTicker(_tick);
  final _t = ValueNotifier<double>(0.0);
  Duration _last = Duration.zero;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync();
  }

  void _tick(Duration d) {
    if (d - _last < _minFrame) return;
    _last = d;
    _t.value = (d.inMicroseconds % _loop.inMicroseconds) / _loop.inMicroseconds;
  }

  void _sync() {
    final run = !widget.still && _foreground;
    if (run && !_ticker.isActive) {
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void didUpdateWidget(AnimatedBackground old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: ValueListenableBuilder<double>(
          valueListenable: _t,
          builder: (_, t, _) => CustomPaint(painter: AnimatedBackgroundPainter(widget.preset, t), size: Size.infinite),
        ),
      );
}
