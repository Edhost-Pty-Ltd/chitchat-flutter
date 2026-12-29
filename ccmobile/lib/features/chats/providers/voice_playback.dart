import 'dart:async';
import 'dart:io';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/data_saver/usage_meter.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/storage/media_service.dart';
import '../../calls/providers/call_controller.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';
import '../widgets/voice_note.dart' show VoicePlayback;

/// What the shared voice-note player is doing.
@immutable
class VoicePlaybackState {
  const VoicePlaybackState({
    this.queue = const [],
    this.index = 0,
    this.playing = false,
    this.loadingId,
    this.openChats = const [],
  });

  /// The note playing and the ones queued after it, in playlist order.
  final List<ChatMessage> queue;
  final int index;
  final bool playing;

  /// Note being fetched after a tap (its bubble shows a spinner).
  final String? loadingId;

  /// Chat screens open, innermost last (the strip hides in the note's chat).
  final List<String> openChats;

  ChatMessage? get current => index < queue.length ? queue[index] : null;
  String? get openChatId => openChats.isEmpty ? null : openChats.last;

  /// The top-of-app strip shows while a note plays outside its chat.
  bool get showStrip => current != null && current!.chatId != openChatId;

  VoicePlaybackState copyWith({
    List<ChatMessage>? queue,
    int? index,
    bool? playing,
    Object? loadingId = _keep,
    List<String>? openChats,
  }) =>
      VoicePlaybackState(
        queue: queue ?? this.queue,
        index: index ?? this.index,
        playing: playing ?? this.playing,
        loadingId: identical(loadingId, _keep) ? this.loadingId : loadingId as String?,
        openChats: openChats ?? this.openChats,
      );

  static const _keep = Object();
}

/// Plays voice notes app-wide, like WhatsApp: playback carries on when the
/// chat is closed or the app goes to the background (iOS "audio" background
/// mode + a playback audio session), and the voice notes that follow the
/// one tapped play next. The queue is a native just_audio playlist, so it
/// moves to the next note even while the app is suspended.
class VoicePlaybackController extends Notifier<VoicePlaybackState> {
  AudioPlayer get _player => VoicePlayback.player;

  /// Bumped on every new tap so stale async work drops its result.
  int _generation = 0;
  bool _extending = false;

  @override
  VoicePlaybackState build() {
    final subs = <StreamSubscription<dynamic>>[
      _player.playerStateStream.listen(_onPlayerState),
      _player.currentIndexStream.listen(_onIndex),
    ];
    ref.onDispose(() {
      for (final s in subs) {
        s.cancel();
      }
    });
    // A call needs the audio route: pause the note when one starts.
    ref.listen(callControllerProvider.select((s) => s != null), (was, inCall) {
      if (inCall && !(was ?? false)) pause();
    });
    return const VoicePlaybackState();
  }

  bool isCurrent(String messageId) => state.current?.id == messageId;

  /// Plays [m] (from [from] if given), or resumes it if it is the current
  /// note. Queues the voice notes sent straight after it.
  Future<void> play(ChatMessage m, {Duration? from}) async {
    final path = m.media?.path;
    if (path == null) return;
    if (isCurrent(m.id)) {
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero, index: state.index);
      } else if (from != null) {
        await _player.seek(from);
      }
      unawaited(_player.play());
      return;
    }
    final generation = ++_generation;
    state = state.copyWith(loadingId: m.id);
    try {
      await _configureSession();
      // Downloaded before: play the file (it still plays after the server
      // has deleted the note, for chats kept on this phone).
      final kept = await keptVoiceNote(path);
      final AudioSource source;
      if (kept != null) {
        source = AudioSource.uri(Uri.file(kept.path), tag: path);
      } else {
        final url = await ref.read(mediaServiceProvider).url(path);
        if (generation != _generation) return;
        source = await _sourceFor(path, url);
      }
      if (generation != _generation) return;
      await _player.setAudioSources([source], initialPosition: from);
      if (generation != _generation) return;
      state = state.copyWith(queue: [m], index: 0, playing: true, loadingId: null);
      unawaited(_player.play());
      unawaited(_extendQueue(generation));
    } on PlayerInterruptedException {
      // A newer tap replaced this one.
    } catch (_) {
      if (generation == _generation) state = state.copyWith(loadingId: null);
      rethrow;
    }
  }

  Future<void> pause() => _player.pause();

  Future<void> toggle() async {
    final m = state.current;
    if (m == null) return;
    if (state.playing) {
      await pause();
      return;
    }
    try {
      await play(m);
    } catch (e) {
      debugPrint('Voice resume: $e');
    }
  }

  Future<void> seek(Duration to) => _player.seek(to);

  /// Stops and clears the queue (the strip's ✕).
  Future<void> stop() async {
    _generation++;
    state = state.copyWith(queue: const [], index: 0, playing: false, loadingId: null);
    await _player.stop();
  }

  // ── Open chats (the strip hides inside the note's own chat) ──

  void chatOpened(String chatId) => _later(() {
        state = state.copyWith(openChats: [...state.openChats, chatId]);
      });

  void chatClosed(String chatId) => _later(() {
        final list = [...state.openChats];
        final i = list.lastIndexOf(chatId);
        if (i < 0) return;
        list.removeAt(i);
        state = state.copyWith(openChats: list);
      });

  /// Chat screens report from initState/dispose, when providers must not
  /// change synchronously.
  void _later(void Function() f) => scheduleMicrotask(() {
        if (ref.mounted) f();
      });

  // ── Player events ──

  void _onPlayerState(PlayerState s) {
    if (s.processingState == ProcessingState.completed) {
      // Played to the end of the queue: clear it so the strip goes away.
      if (state.current != null) {
        state = state.copyWith(queue: const [], index: 0, playing: false);
        unawaited(_player.stop());
      }
      return;
    }
    if (s.playing != state.playing) state = state.copyWith(playing: s.playing);
  }

  void _onIndex(int? i) {
    if (i == null || i == state.index || i >= state.queue.length) return;
    state = state.copyWith(index: i);
    // On the last queued note: look for any sent since.
    if (i == state.queue.length - 1) unawaited(_extendQueue(_generation));
  }

  /// Appends the voice notes sent straight after the last queued one. Hidden
  /// messages (deleted, deleted for me, system) are skipped; any other
  /// message ends the run, as in WhatsApp.
  Future<void> _extendQueue(int generation) async {
    if (_extending) return;
    final last = state.queue.isEmpty ? null : state.queue.last;
    final after = last?.createdAt;
    // A view-once note plays on its own (it is opened by being played).
    if (last == null || after == null || last.viewOnce) return;
    _extending = true;
    try {
      final uid = ref.read(currentUidProvider);
      final later = await ref.read(chatRepositoryProvider).messagesAfter(last.chatId, after);
      final next = <ChatMessage>[];
      for (final m in later) {
        if (m.deletedForEveryone || m.isSystem || (uid != null && m.deletedFor.contains(uid))) continue;
        if (m.type != MessageType.voice || m.media == null || m.viewOnce) break;
        next.add(m);
      }
      if (next.isEmpty || generation != _generation) return;
      final media = ref.read(mediaServiceProvider);
      final urls = await Future.wait(next.map((m) => media.url(m.media!.path).then<String?>((u) => u, onError: (_) => null)));
      // Queue up to the first note that could not be resolved.
      final ok = <ChatMessage>[];
      final sources = <AudioSource>[];
      for (var i = 0; i < next.length; i++) {
        final u = urls[i];
        if (u == null) break;
        ok.add(next[i]);
        sources.add(await _sourceFor(next[i].media!.path, u, tag: next[i].id));
      }      if (sources.isEmpty || generation != _generation || !ref.mounted) return;
      await _player.addAudioSources(sources);
      if (generation != _generation) return;
      state = state.copyWith(queue: [...state.queue, ...ok]);
    } catch (e) {
      debugPrint('Voice queue: $e');
    } finally {
      _extending = false;
    }
  }

  /// Playback category (spoken audio): keeps playing with the screen locked
  /// or another app open, and pauses other audio. Re-applied after calls and
  /// recording, which switch the session to play-and-record.
  Future<void> _configureSession() async {
    try {
      // Always re-applied: calls and the recorder change the native session
      // without telling audio_session.
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
    } catch (e) {
      debugPrint('Voice audio session: $e');
    }
  }

  /// Returns an [AudioSource] for [storagePath] / [url].
  /// On mobile the file is downloaded once into the voice-note cache
  /// (app-support/voice_cache/) and replayed from disk on subsequent plays
  /// — no data used after the first listen. On web the URL is used directly
  /// because there is no writable filesystem.
  Future<AudioSource> _sourceFor(String storagePath, String url, {String? tag}) async {
    if (kIsWeb || PlatformInfo.isWeb) {
      return AudioSource.uri(Uri.parse(url), tag: tag ?? storagePath);
    }
    try {
      final file = await _voiceFile(storagePath);
      if (!await file.exists()) {
        final client = HttpClient();
        final req = await client.getUrl(Uri.parse(url));
        final res = await req.close();
        if (res.statusCode == 200) {
          await file.parent.create(recursive: true);
          final tmp = File('${file.path}.part');
          await res.pipe(tmp.openWrite());
          await tmp.rename(file.path);
          UsageMeter.instance.recordReceived(UsageKind.voice, await file.length(), chatId: chatIdOfStoragePath(storagePath));
        }
        client.close();
      }
      if (await file.exists()) {
        return AudioSource.uri(Uri.file(file.path), tag: tag ?? storagePath);
      }
    } catch (e) {
      debugPrint('[voice] cache write failed: $e');
    }
    return AudioSource.uri(Uri.parse(url), tag: tag ?? storagePath);
  }

  /// The voice-note file for [storagePath] (it may not exist yet).
  static Future<File> _voiceFile(String storagePath) async {
    final dir = await _cacheDir();
    // Stable file name: last path segment without the query string.
    final name = storagePath.split('/').last.split('?').first;
    return File('${dir.path}/${storagePath.hashCode.abs()}_$name');
  }

  /// Where the voice note for [storagePath] is kept (restoring a backup).
  static Future<File> voiceNoteFile(String storagePath) => _voiceFile(storagePath);

  /// The downloaded voice note, if it is on this phone.
  static Future<File?> keptVoiceNote(String storagePath) async {
    if (kIsWeb || PlatformInfo.isWeb) return null;
    try {
      final f = await _voiceFile(storagePath);
      return await f.exists() ? f : null;
    } catch (_) {
      return null;
    }
  }

  /// Download a voice note into the cache now (chats kept on this phone).
  static Future<void> keepVoiceNote(String storagePath, String url) async {
    if (kIsWeb || PlatformInfo.isWeb) return;
    final file = await _voiceFile(storagePath);
    if (await file.exists()) return;
    final client = HttpClient();
    try {
      final res = await (await client.getUrl(Uri.parse(url))).close();
      if (res.statusCode != 200) return;
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.part');
      await res.pipe(tmp.openWrite());
      await tmp.rename(file.path);
      UsageMeter.instance.recordReceived(UsageKind.voice, await file.length(), chatId: chatIdOfStoragePath(storagePath));
    } finally {
      client.close();
    }
  }

  static Future<Directory> _cacheDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/voice_cache');
    await dir.create(recursive: true);
    return dir;
  }
}

final voicePlaybackProvider =
    NotifierProvider<VoicePlaybackController, VoicePlaybackState>(VoicePlaybackController.new);
