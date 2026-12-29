import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/media/video_edit.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/dialogs.dart';

/// Background audio for a status: a clip from a file on this phone. ChitChat
/// has no licensed music library; people add songs and sounds they own.
const kStatusAudioClip = Duration(seconds: 15);

/// A file this big is not accepted (the clip is cut to 15 s when the phone can).
const kStatusAudioMaxBytes = 12 * 1024 * 1024;

/// The clip a person chose. [file] is cut to the clip (so [startMs] is 0) or,
/// where the phone cannot cut audio, the whole file with [startMs] set.
class StatusAudioChoice {
  const StatusAudioChoice({required this.file, required this.name, required this.startMs, required this.clipMs});
  final File file;
  final String name;
  final int startMs;
  final int clipMs;
}

/// "Song.name_v2.mp3" -> "Song.name_v2".
String audioTitleFromFile(String path) {
  final file = path.split(RegExp(r'[\\/]')).last;
  final dot = file.lastIndexOf('.');
  final base = dot > 0 ? file.substring(0, dot) : file;
  final t = base.replaceAll(RegExp(r'[_]+'), ' ').trim();
  return t.isEmpty ? 'Audio' : (t.length > 60 ? t.substring(0, 60) : t);
}

/// The latest start for a [clip] long clip in a track of [length], in ms.
int maxClipStartMs(Duration length, {Duration clip = kStatusAudioClip}) =>
    length > clip ? (length - clip).inMilliseconds : 0;

/// Pick an audio file, then choose where the 15 second clip starts.
/// Returns null when cancelled.
Future<StatusAudioChoice?> pickStatusAudio(BuildContext context) async {
  final picked = await FilePicker.pickFiles(type: FileType.audio);
  final f = picked.isEmpty ? null : picked.first;
  final path = f?.path;
  if (path == null || !context.mounted) return null;
  final file = File(path);
  if (await file.length() > kStatusAudioMaxBytes) {
    if (context.mounted) showSnack(context, 'That file is too large. Pick one under 12 MB.');
    return null;
  }
  if (!context.mounted) return null;
  return showAppSheet<StatusAudioChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    isDismissible: true,
    builder: (_) => _ClipSheet(file: file),
  );
}

class _ClipSheet extends StatefulWidget {
  const _ClipSheet({required this.file});
  final File file;

  @override
  State<_ClipSheet> createState() => _ClipSheetState();
}

class _ClipSheetState extends State<_ClipSheet> {
  final _player = AudioPlayer();
  Duration _length = Duration.zero;
  double _startMs = 0;
  bool _ready = false;
  bool _failed = false;
  bool _saving = false;
  StreamSubscription<Duration>? _pos;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final d = await _player.setFilePath(widget.file.path);
      if (!mounted) return;
      _length = d ?? Duration.zero;
      if (_length == Duration.zero) throw StateError('unknown length');
      // Stay inside the chosen clip while previewing.
      _pos = _player.positionStream.listen((p) {
        final end = Duration(milliseconds: _startMs.round()) + kStatusAudioClip;
        if (_player.playing && p >= end) unawaited(_player.seek(Duration(milliseconds: _startMs.round())));
      });
      setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    unawaited(_pos?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_player.playing) {
      await _player.pause();
    } else {
      await _player.seek(Duration(milliseconds: _startMs.round()));
      unawaited(_player.play());
    }
    if (mounted) setState(() {});
  }

  Future<void> _use() async {
    setState(() => _saving = true);
    await _player.pause();
    final start = Duration(milliseconds: _startMs.round());
    final clip = _length < kStatusAudioClip ? _length : kStatusAudioClip;
    var file = widget.file;
    var startMs = start.inMilliseconds;
    // Cut the clip into its own file where the phone can (iOS and Android).
    // The cut is a pure copy of the audio data (no re-encode). When it is not
    // possible the whole file is kept and the viewer plays only the clip.
    if (VideoEdit.supported && _length > kStatusAudioClip) {
      try {
        file = await VideoEdit.trim(widget.file.path, start, start + clip);
        startMs = 0;
      } catch (_) {
        file = widget.file;
      }
    }
    if (!mounted) return;
    Navigator.pop(
      context,
      StatusAudioChoice(file: file, name: audioTitleFromFile(widget.file.path), startMs: startMs, clipMs: clip.inMilliseconds),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxStart = maxClipStartMs(_length).toDouble();
    final start = Duration(milliseconds: _startMs.round());
    final end = _length > kStatusAudioClip ? start + kStatusAudioClip : _length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.lg),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Choose a 15 second clip', style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
          Gap.h4,
          Text(audioTitleFromFile(widget.file.path), style: theme.textTheme.bodyMedium, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
          Gap.h16,
          if (_failed)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Gap.xl),
              child: Text("This file can't be played. Try another one.", textAlign: TextAlign.center),
            )
          else if (!_ready)
            const Padding(padding: EdgeInsets.symmetric(vertical: Gap.xl), child: Center(child: CircularProgressIndicator.adaptive()))
          else ...[
            Row(children: [
              IconButton.filledTonal(
                tooltip: _player.playing ? 'Pause' : 'Play clip',
                onPressed: _toggle,
                icon: Icon(_player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
              ),
              Expanded(
                child: Slider(
                  value: _startMs.clamp(0, maxStart == 0 ? 1 : maxStart),
                  max: maxStart == 0 ? 1 : maxStart,
                  onChanged: maxStart == 0
                      ? null
                      : (v) {
                          setState(() => _startMs = v);
                          if (_player.playing) unawaited(_player.seek(Duration(milliseconds: v.round())));
                        },
                ),
              ),
            ]),
            Text(
              '${durationLabel(start)} to ${durationLabel(end)} of ${durationLabel(_length)}',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
          Gap.h16,
          FilledButton(onPressed: _ready && !_saving ? _use : null, child: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Use this clip')),
        ]),
      ),
    );
  }
}

/// "♪ song name" chip shown on a status that has audio.
class StatusAudioChip extends StatelessWidget {
  const StatusAudioChip({super.key, required this.name, this.onRemove});
  final String name;

  /// Editor: a small X to take the audio off.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 240),
        padding: EdgeInsets.fromLTRB(12, 6, onRemove == null ? 12 : 4, 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Text('♪', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          if (onRemove != null)
            GestureDetector(
              onTap: onRemove,
              child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 16, color: Colors.white70)),
            ),
        ]),
      );
}
