import 'dart:math' as math;

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// The one voice-note player (only one note plays at a time). Driven by
/// [VoicePlaybackController] in providers/voice_playback.dart.
class VoicePlayback {
  static final player = AudioPlayer();

  /// Playback speed for every note (WhatsApp keeps it between notes).
  static double speed = 1;
  static const speeds = [1.0, 1.5, 2.0];

  static Future<double> nextSpeed() async {
    speed = speeds[(speeds.indexOf(speed) + 1) % speeds.length];
    await player.setSpeed(speed);
    return speed;
  }
}

/// WhatsApp-style waveform: thin rounded bars, the played part in [color],
/// the rest in [rest], and a round thumb at the play position ([thumb] null
/// draws none).
class WaveformPainter extends CustomPainter {
  WaveformPainter(this.bars, this.progress, this.color, {Color? rest, this.thumb})
      : rest = rest ?? color.withValues(alpha: 0.35);
  final List<double> bars;
  final double progress;
  final Color color;
  final Color rest;
  final Color? thumb;

  static const thumbRadius = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    // Room at both ends so the thumb is never cut off.
    final inset = thumb == null ? 0.0 : thumbRadius;
    final width = size.width - 2 * inset;
    final step = width / bars.length;
    final barWidth = math.max(1.8, math.min(3.0, step * 0.55));
    final at = inset + width * progress.clamp(0.0, 1.0);
    for (var i = 0; i < bars.length; i++) {
      final h = math.max(3.0, bars[i].clamp(0.08, 1.0) * size.height);
      final x = inset + i * step + step / 2;
      final paint = Paint()
        ..color = x <= at ? color : rest
        ..strokeCap = StrokeCap.round
        ..strokeWidth = barWidth;
      canvas.drawLine(Offset(x, (size.height - h) / 2), Offset(x, (size.height + h) / 2), paint);
    }
    final t = thumb;
    if (t != null) canvas.drawCircle(Offset(at, size.height / 2), thumbRadius, Paint()..color = t);
  }

  @override
  bool shouldRepaint(WaveformPainter old) =>
      old.progress != progress || old.bars != bars || old.color != color || old.rest != rest || old.thumb != thumb;
}

/// Slim progress line for audio files: the played part in [color], the rest
/// in [rest], and a round thumb at the play position.
class AudioLinePainter extends CustomPainter {
  AudioLinePainter(this.progress, this.color, {required this.rest});
  final double progress;
  final Color color;
  final Color rest;
  static const thumbRadius = 6.0;
  static const _thickness = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final from = thumbRadius;
    final to = size.width - thumbRadius;
    final at = from + (to - from) * progress.clamp(0.0, 1.0);
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _thickness;
    canvas.drawLine(Offset(from, y), Offset(to, y), line..color = rest);
    canvas.drawLine(Offset(from, y), Offset(at, y), line..color = color);
    canvas.drawCircle(Offset(at, y), thumbRadius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(AudioLinePainter old) => old.progress != progress || old.color != color || old.rest != rest;
}
