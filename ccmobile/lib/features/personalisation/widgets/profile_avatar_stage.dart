import 'dart:math' as math;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../../../core/data_saver/data_saver.dart';
import '../../../core/storage/media_service.dart';
import '../domain/profile_look.dart';

/// A profile photo with its effect ring and, when set, the looping muted
/// profile video on top of the photo. Use it only in profile views: lists
/// keep the plain static photo.
///
/// [child] is the normal avatar (static first frame). [photoSize] is the
/// diameter of the photo inside [size] (smaller when a status ring is shown).
class ProfileAvatarStage extends ConsumerWidget {
  const ProfileAvatarStage({super.key, required this.look, required this.size, required this.child, this.photoSize, this.showVideo = true});
  final ProfileLook look;
  final double size;
  final double? photoSize;
  final bool showVideo;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (look.effect == ProfileEffect.none && look.avatarVideoPath == null) return child;
    final saver = ref.watch(dataSaverProvider.select((s) => s.ultra));
    final still = saver || MediaQuery.disableAnimationsOf(context);
    final photo = photoSize ?? size;
    final pad = size * 0.14;
    return SizedBox(
      width: size + pad * 2,
      height: size + pad * 2,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (look.effect != ProfileEffect.none)
            Positioned.fill(child: _EffectRing(effect: look.effect, avatarSize: size, still: still)),
          child,
          if (showVideo && look.avatarVideoPath != null && !still) LoopingAvatarVideo(path: look.avatarVideoPath!, size: photo),
        ],
      ),
    );
  }
}

/// A muted, looping, circular video. Fades in over the still photo once the
/// first frame is ready, and stops with the screen (TickerMode / dispose).
class LoopingAvatarVideo extends ConsumerStatefulWidget {
  const LoopingAvatarVideo({super.key, required this.path, required this.size});
  final String path;
  final double size;

  @override
  ConsumerState<LoopingAvatarVideo> createState() => _LoopingAvatarVideoState();
}

class _LoopingAvatarVideoState extends ConsumerState<LoopingAvatarVideo> {
  VideoPlayerController? _c;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final url = await ref.read(mediaServiceProvider).url(widget.path);
      if (!mounted) return;
      final c = VideoPlayerController.networkUrl(Uri.parse(url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      _c = c;
      await c.initialize();
      await c.setVolume(0);
      await c.setLooping(true);
      await c.play();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      // The still photo stays.
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (!_ready || c == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ClipOval(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
          ),
        ),
      ),
    );
  }
}

class _EffectRing extends StatefulWidget {
  const _EffectRing({required this.effect, required this.avatarSize, required this.still});
  final ProfileEffect effect;
  final double avatarSize;
  final bool still;

  @override
  State<_EffectRing> createState() => _EffectRingState();
}

class _EffectRingState extends State<_EffectRing> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((d) => _t.value = (d.inMilliseconds % 6000) / 6000);
  final _t = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    if (!widget.still) _ticker.start();
  }

  @override
  void didUpdateWidget(_EffectRing old) {
    super.didUpdateWidget(old);
    if (widget.still && _ticker.isActive) _ticker.stop();
    if (!widget.still && !_ticker.isActive) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: ValueListenableBuilder<double>(
          valueListenable: _t,
          builder: (_, t, _) => CustomPaint(painter: EffectRingPainter(widget.effect, widget.avatarSize, t)),
        ),
      );
}

/// Draws the ring around a circle of [avatarSize] centred in the canvas.
class EffectRingPainter extends CustomPainter {
  EffectRingPainter(this.effect, this.avatarSize, this.t);
  final ProfileEffect effect;
  final double avatarSize;
  final double t;

  static const _tau = math.pi * 2;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = avatarSize / 2 + avatarSize * 0.05;
    final w = math.max(2.5, avatarSize * 0.035);
    switch (effect) {
      case ProfileEffect.none:
        break;
      case ProfileEffect.aurora:
        final rect = Rect.fromCircle(center: c, radius: r);
        final shader = SweepGradient(
          transform: GradientRotation(t * _tau),
          colors: const [Color(0xFF2DD4BF), Color(0xFF8B5CF6), Color(0xFFEC4899), Color(0xFF2DD4BF)],
        ).createShader(rect);
        canvas.drawCircle(c, r, Paint()..shader = shader..style = PaintingStyle.stroke..strokeWidth = w..maskFilter = MaskFilter.blur(BlurStyle.normal, w));
        canvas.drawCircle(c, r, Paint()..shader = shader..style = PaintingStyle.stroke..strokeWidth = w);
      case ProfileEffect.pulse:
        final k = 0.5 + 0.5 * math.sin(t * _tau * 2);
        const colour = Color(0xFF38A3E8);
        canvas.drawCircle(c, r + w * 1.5 * k, Paint()..color = colour.withValues(alpha: 0.18 + 0.2 * k)..style = PaintingStyle.stroke..strokeWidth = w * 3..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 2));
        canvas.drawCircle(c, r, Paint()..color = colour..style = PaintingStyle.stroke..strokeWidth = w);
      case ProfileEffect.orbit:
        const colour = Color(0xFFF5B82E);
        final rect = Rect.fromCircle(center: c, radius: r);
        final paint = Paint()..color = colour..style = PaintingStyle.stroke..strokeWidth = w..strokeCap = StrokeCap.round;
        const dashes = 14;
        for (var i = 0; i < dashes; i++) {
          final start = t * _tau + i * _tau / dashes;
          canvas.drawArc(rect, start, _tau / dashes * 0.55, false, paint);
        }
      case ProfileEffect.sparkle:
        canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.35)..style = PaintingStyle.stroke..strokeWidth = w * 0.6);
        for (var i = 0; i < 8; i++) {
          final a = i * _tau / 8 + t * _tau * 0.25;
          final tw = 0.5 + 0.5 * math.sin(t * _tau * 3 + i * 1.7);
          final p = c + Offset(math.cos(a), math.sin(a)) * r;
          final s = w * (0.8 + 1.4 * tw);
          final star = Path()
            ..moveTo(p.dx, p.dy - s * 1.6)
            ..lineTo(p.dx + s * 0.4, p.dy - s * 0.4)
            ..lineTo(p.dx + s * 1.6, p.dy)
            ..lineTo(p.dx + s * 0.4, p.dy + s * 0.4)
            ..lineTo(p.dx, p.dy + s * 1.6)
            ..lineTo(p.dx - s * 0.4, p.dy + s * 0.4)
            ..lineTo(p.dx - s * 1.6, p.dy)
            ..lineTo(p.dx - s * 0.4, p.dy - s * 0.4)
            ..close();
          canvas.drawPath(star, Paint()..color = (i.isEven ? const Color(0xFFFFD54F) : const Color(0xFF80DEEA)).withValues(alpha: 0.45 + 0.55 * tw));
        }
    }
  }

  @override
  bool shouldRepaint(EffectRingPainter old) => old.t != t || old.effect != effect || old.avatarSize != avatarSize;
}
