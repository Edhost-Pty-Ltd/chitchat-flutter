import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../domain/status_models.dart';
import '../providers/status_upload.dart'; 

/// Voice status: record up to 60 s on a coloured card, listen back, send.
/// Tap the mic to start and stop, or hold it and release to stop.
class VoiceStatusScreen extends ConsumerStatefulWidget {
  const VoiceStatusScreen({super.key});

  @override
  ConsumerState<VoiceStatusScreen> createState() => _VoiceStatusScreenState();
}

class _VoiceStatusScreenState extends ConsumerState<VoiceStatusScreen>
    with WidgetsBindingObserver {
  static const _max = Duration(seconds: 60);

  final _recorder = AudioRecorder();
  final _player = AudioPlayer();
  StreamSubscription<Amplitude>? _ampSub;
  Timer? _ticker;
  final List<double> _levels = [];
  int _colour = 0;
  bool _recording = false;
  bool _playing = false;
  bool _sending = false;
  bool _closing = false;
  bool _recorderDisposed = false;
  bool _playerDisposed = false;
  Duration _elapsed = Duration.zero;
  DateTime? _startedAt;
  File? _file;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _player.playerStateStream.listen((s) {
      if (!mounted) return;
      final done = s.processingState == ProcessingState.completed;
      setState(() => _playing = s.playing && !done);
      if (done) _player.seek(Duration.zero).then((_) => _player.pause());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ampSub?.cancel();
    _ticker?.cancel();
    if (!_recorderDisposed) unawaited(_recorder.dispose());
    if (!_playerDisposed) unawaited(_player.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // Never leave the microphone capturing in the background.
      unawaited(_cancelActiveRecording());
      unawaited(_player.pause());
    }
  }

  Future<void> _cancelActiveRecording() async {
    _ticker?.cancel();
    await _ampSub?.cancel();
    _ampSub = null;
    var active = _recording;
    if (!active && !_recorderDisposed) {
      try {
        active = await _recorder.isRecording();
      } catch (_) {}
    }
    if (!active) return;
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {}
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    _recording = false;
    if (mounted && !_closing) {
      setState(() {
        _file = null;
        _elapsed = Duration.zero;
        _levels.clear();
      });
    }
  }

  Future<void> _release({required bool deleteFile}) async {
    await _cancelActiveRecording();
    try {
      await _player.stop();
    } catch (_) {}
    if (deleteFile) {
      final file = _file;
      if (file != null) {
        try {
          await file.delete();
        } catch (_) {}
      }
      _file = null;
    }
    if (!_recorderDisposed) {
      _recorderDisposed = true;
      await _recorder.dispose().catchError((_) {});
    }
    if (!_playerDisposed) {
      _playerDisposed = true;
      await _player.dispose().catchError((_) {});
    }
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    await _release(deleteFile: true);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _start() async {
    if (_recording || _sending || _closing || _recorderDisposed) return;
    if (!await _recorder.hasPermission()) {
      if (mounted) showSnack(context, 'Allow microphone access to record a voice status.', error: true);
      return;
    }
    await _player.stop();
    final old = _file;
    if (old != null) {
      try {
        await old.delete();
      } catch (_) {}
      _file = null;
    }
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/voice_status_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100, numChannels: 1),
      path: path,
    );
     
    HapticFeedback.mediumImpact();
    _levels.clear();
    _startedAt = DateTime.now();
    _ampSub = _recorder.onAmplitudeChanged(const Duration(milliseconds: 100)).listen((a) {
      // dBFS (-60..0) to 0..1.
      final v = ((a.current + 60) / 60).clamp(0.05, 1.0);
      if (mounted) setState(() => _levels.add(v));
    });
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      final e = DateTime.now().difference(_startedAt!);
      if (e >= _max) {
        _stop();
      } else if (mounted) {
        setState(() => _elapsed = e);
      }
    });
    setState(() {
      _recording = true;
      _file = null;
      _elapsed = Duration.zero;
    });
  }

  Future<void> _stop() async {
    if (!_recording) return;
    _ticker?.cancel();
    await _ampSub?.cancel();
    final path = await _recorder.stop();
    final length = DateTime.now().difference(_startedAt!);
    HapticFeedback.lightImpact();
    if (!mounted) return;
    setState(() {
      _recording = false;
      _elapsed = length > _max ? _max : length;
    });
    if (path == null || length < const Duration(seconds: 1)) {
      if (path != null) {
        try {
          await File(path).delete();
        } catch (_) {}
      }
      if (mounted) showSnack(context, 'Hold a little longer to record.');
      return;
    }
    _file = File(path);
    await _player.setFilePath(path);
    if (mounted) setState(() {});
  }

  Future<void> _togglePlay() async {
    if (_file == null) return;
    _playing ? await _player.pause() : await _player.play();
  }

  Future<void> _send() async {
    final file = _file;
    if (file == null || _sending || _closing) return;
    setState(() => _sending = true);
    final uploads = ref.read(statusUploadsProvider.notifier);
    final durationMs = _elapsed.inMilliseconds;
    final backgroundColor = kStatusColours[_colour].bg;
    _closing = true;
    // Release iOS audio first, then close exactly as the X button does. Keep
    // the recorded file for the background uploader.
    await _release(deleteFile: false);
    if (!mounted) return;
    Navigator.of(context).pop();
    uploads.postVoice(
      file: file,
      durationMs: durationMs,
      backgroundColor: backgroundColor,
    );
  }

  Future<void> _discard() async {
    await _player.stop();
    final file = _file;
    if (file != null) {
      try {
        await file.delete();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _file = null;
      _levels.clear();
      _elapsed = Duration.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bg = Color(kStatusColours[_colour].bg);
    final hasClip = _file != null && !_recording;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_close());
        },
        child: Scaffold(
          backgroundColor: bg,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(children: [
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: _close,
                ),
                const Expanded(
                  child: Text(
                    'Voice status',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Background colour',
                  icon: const Icon(Icons.palette_outlined, color: Colors.white),
                  onPressed: () => setState(() => _colour = (_colour + 1) % kStatusColours.length),
                ),
              ]),
            ),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(
                  durationLabel(_elapsed),
                  style: const TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]),
                ),
                const SizedBox(height: 4),
                Text(
                  _recording ? 'Recording… up to 1:00' : (hasClip ? 'Listen back, then send' : 'Tap or hold the mic to record'),
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 28),
                SizedBox(height: 64, child: _Levels(levels: _levels)),
                const SizedBox(height: 36),
                if (hasClip)
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    _RoundAction(icon: Icons.delete_outline_rounded, tooltip: 'Discard', onTap: _discard),
                    const SizedBox(width: 24),
                    _RoundAction(
                      icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      tooltip: _playing ? 'Pause' : 'Play',
                      size: 72,
                      filled: true,
                      onTap: _togglePlay,
                    ),
                    const SizedBox(width: 24),
                    _RoundAction(icon: Icons.mic_rounded, tooltip: 'Record again', onTap: _start),
                  ])
                else
                  GestureDetector(
                    onTap: () => _recording ? _stop() : _start(),
                    onLongPressStart: (_) => _start(),
                    onLongPressEnd: (_) => _stop(),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: _recording ? 104 : 92,
                      height: _recording ? 104 : 92,
                      decoration: BoxDecoration(
                        color: _recording ? const Color(0xFFE5253B) : Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 16)],
                      ),
                      child: Icon(
                        _recording ? Icons.stop_rounded : Icons.mic_rounded,
                        size: 46,
                        color: _recording ? Colors.white : bg,
                      ),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                  onPressed: hasClip && !_sending ? _send : null,
                  icon: _sending
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                      : const Icon(Icons.send_rounded),
                  label: const Text('Send', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ]),
        ),
      ),
      ),
    );
  }
}

/// Live level bars while recording (newest on the right).
class _Levels extends StatelessWidget {
  const _Levels({required this.levels});
  final List<double> levels;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final count = (box.maxWidth / 6).floor().clamp(10, 80);
        final shown = levels.length > count ? levels.sublist(levels.length - count) : levels;
        return Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
          for (final v in shown)
            Container(
              width: 3,
              height: 6 + 58 * v,
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(2)),
            ),
        ]);
      });
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.tooltip, required this.onTap, this.size = 56, this.filled = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: filled ? Colors.white : Colors.white.withValues(alpha: 0.2),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(icon, color: filled ? Colors.black : Colors.white, size: size * 0.5),
            ),
          ),
        ),
      );
}
