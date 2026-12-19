import 'dart:math' as math;
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// The one voice-note player (only one note plays at a time). Driven by
/// [VoicePlaybackController] in providers/voice_playback.dart.
class VoicePlayback {
  static final player = AudioPlayer();
}

class WaveformPainter extends CustomPainter {
  WaveformPainter(this.bars, this.progress, this.color);
  final List<double> bars;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final step = size.width / bars.length;
    final barWidth = math.max(2.0, step * 0.55);
    for (var i = 0; i < bars.length; i++) {
      final h = (bars[i].clamp(0.08, 1.0)) * size.height;
      final played = i / bars.length <= progress;
      final paint = Paint()
        ..color = played ? color : color.withValues(alpha: 0.35)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = barWidth;
      final x = i * step + step / 2;
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(WaveformPainter old) =>
      old.progress != progress || old.bars != bars || old.color != color;
}
