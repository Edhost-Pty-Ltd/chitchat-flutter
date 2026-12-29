import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data_saver.dart' show bytesSaved;

/// What the data was used for.
enum UsageKind {
  message('Messages'),
  photo('Photos'),
  video('Videos'),
  voice('Voice notes'),
  document('Documents'),
  call('Calls');

  const UsageKind(this.label);
  final String label;

  /// Kind of a chat media path (`chats/{chatId}/voice/..`, `.../media/x.mp4`).
  static UsageKind fromPath(String path, {String? mime}) {
    final p = path.toLowerCase();
    if (p.contains('/voice/')) return voice;
    final m = mime?.toLowerCase();
    final ext = p.contains('.') ? p.split('?').first.split('.').last : '';
    if (m != null && m.startsWith('image/') || const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic'}.contains(ext)) {
      return photo;
    }
    if (m != null && m.startsWith('video/') || const {'mp4', 'mov', 'm4v', '3gp', 'webm', 'mkv'}.contains(ext)) {
      return video;
    }
    if (m != null && m.startsWith('audio/') || const {'m4a', 'aac', 'mp3', 'wav', 'ogg', 'opus'}.contains(ext)) {
      return voice;
    }
    return document;
  }
}

/// One chat's share of a month.
class ChatUsage {
  ChatUsage({this.messages = 0, this.bytes = 0});
  int messages;
  int bytes;
}

/// Everything counted in one calendar month. Counters are plain ints keyed by
/// name so older saved months keep loading when new counters are added.
class MonthUsage {
  MonthUsage([Map<String, int>? counters, Map<String, ChatUsage>? chats])
      : counters = counters ?? {},
        chats = chats ?? {};
  final Map<String, int> counters;
  final Map<String, ChatUsage> chats;

  int _c(String k) => counters[k] ?? 0;

  int sent(UsageKind k) => _c('tx.${k.name}');
  int received(UsageKind k) => _c('rx.${k.name}');
  int get totalSent => UsageKind.values.fold(0, (a, k) => a + sent(k));
  int get totalReceived => UsageKind.values.fold(0, (a, k) => a + received(k));
  int get totalUsed => totalSent + totalReceived;
  int used(UsageKind k) => sent(k) + received(k);

  int get messagesSent => _c('n.msgSent');
  int get messagesReceived => _c('n.msgRecv');
  int get mediaSent => _c('n.mediaSent');
  int get mediaReceived => _c('n.mediaRecv');
  Duration get voiceNotes => Duration(milliseconds: _c('ms.voice'));
  Duration get calls => Duration(milliseconds: _c('ms.call'));
  Duration get videoCalls => Duration(milliseconds: _c('ms.videoCall'));

  int get savedByCompression => _c('save.upload');
  int get savedBySkippedDownloads => _c('save.download');
  int get savedByCalls => _c('save.call');
  int get totalSaved => savedByCompression + savedBySkippedDownloads + savedByCalls;

  /// Chats by messages this month, busiest first.
  List<MapEntry<String, ChatUsage>> topChats({int limit = 5}) {
    final list = chats.entries.where((e) => e.value.messages > 0).toList()
      ..sort((a, b) => b.value.messages.compareTo(a.value.messages));
    return list.take(limit).toList();
  }

  Map<String, dynamic> toJson() => {
        'c': counters,
        'chats': {
          for (final e in chats.entries) e.key: [e.value.messages, e.value.bytes],
        },
      };

  factory MonthUsage.fromJson(Map<String, dynamic> j) {
    final counters = <String, int>{
      for (final e in ((j['c'] as Map?) ?? const {}).entries)
        if (e.value is num) e.key as String: (e.value as num).toInt(),
    };
    final chats = <String, ChatUsage>{};
    for (final e in ((j['chats'] as Map?) ?? const {}).entries) {
      final v = e.value;
      if (v is List && v.length >= 2) chats[e.key as String] = ChatUsage(messages: (v[0] as num).toInt(), bytes: (v[1] as num).toInt());
    }
    return MonthUsage(counters, chats);
  }
}

/// Where the meter keeps its numbers.
abstract class UsageStore {
  String? read(String key);
  Future<void> write(String key, String value);
  Iterable<String> keys();
  Future<void> remove(String key);
}

class PrefsUsageStore implements UsageStore {
  PrefsUsageStore(this._p);
  final SharedPreferences _p;
  @override
  String? read(String key) => _p.getString(key);
  @override
  Future<void> write(String key, String value) => _p.setString(key, value);
  @override
  Iterable<String> keys() => _p.getKeys();
  @override
  Future<void> remove(String key) => _p.remove(key);
}

class MemoryUsageStore implements UsageStore {
  final map = <String, String>{};
  @override
  String? read(String key) => map[key];
  @override
  Future<void> write(String key, String value) async => map[key] = value;
  @override
  Iterable<String> keys() => map.keys.toList();
  @override
  Future<void> remove(String key) async => map.remove(key);
}

/// "My ChitChat usage": counts what this phone sends and receives, kept on
/// the phone only (nothing is uploaded). Bytes are what the app measured at
/// upload and download; calls and message text are estimates.
class UsageMeter extends ChangeNotifier {
  UsageMeter({UsageStore? store, DateTime Function()? clock, this.persistDelay = const Duration(seconds: 4)})
      : _store = store ?? MemoryUsageStore(),
        _clock = clock ?? DateTime.now {
    _load();
  }

  /// The app-wide meter (set up in bootstrap; a memory-only one until then).
  static UsageMeter instance = UsageMeter();

  static void init(SharedPreferences prefs) => instance = UsageMeter(store: PrefsUsageStore(prefs));

  static const _prefix = 'usage_v1_';
  static const _sinceKey = 'usage_v1_since';
  static const _marksKey = 'usage_v1_marks';
  static const keepMonths = 6;

  final UsageStore _store;
  final DateTime Function() _clock;
  final Duration persistDelay;
  final _months = <String, MonthUsage>{};
  final _marks = <String, int>{};
  int _since = 0;
  Timer? _timer;
  final _dirty = <String>{};
  bool _marksDirty = false;

  static String monthKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

  void _load() {
    final s = int.tryParse(_store.read(_sinceKey) ?? '');
    _since = s ?? _clock().millisecondsSinceEpoch;
    if (s == null) unawaited(_store.write(_sinceKey, '$_since'));
    try {
      final raw = _store.read(_marksKey);
      if (raw != null) {
        for (final e in (jsonDecode(raw) as Map).entries) {
          _marks[e.key as String] = (e.value as num).toInt();
        }
      }
    } catch (_) {}
    // Old months go after [keepMonths].
    final cutoff = monthKey(DateTime(_clock().year, _clock().month - keepMonths));
    for (final k in _store.keys().toList()) {
      if (k.startsWith(_prefix) && RegExp(r'^usage_v1_\d{4}-\d{2}$').hasMatch(k) && k.substring(_prefix.length).compareTo(cutoff) < 0) {
        unawaited(_store.remove(k));
      }
    }
  }

  /// The numbers of the month containing [at] (now by default).
  MonthUsage month([DateTime? at]) {
    final key = monthKey(at ?? _clock());
    return _months[key] ??= () {
      final raw = _store.read('$_prefix$key');
      if (raw == null) return MonthUsage();
      try {
        return MonthUsage.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      } catch (_) {
        return MonthUsage();
      }
    }();
  }

  MonthUsage get current => month();

  void _touch() {
    final key = monthKey(_clock());
    _dirty.add(key);
    notifyListeners();
    if (persistDelay == Duration.zero) {
      unawaited(flush());
      return;
    }
    _timer ??= Timer(persistDelay, () {
      _timer = null;
      unawaited(flush());
    });
  }

  /// Saves what changed (also called when the app goes to the background).
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    for (final key in _dirty.toList()) {
      final m = _months[key];
      if (m != null) await _store.write('$_prefix$key', jsonEncode(m.toJson()));
    }
    _dirty.clear();
    if (_marksDirty) {
      _marksDirty = false;
      await _store.write(_marksKey, jsonEncode(_marks));
    }
  }

  void _add(String key, int by) {
    if (by <= 0) return;
    final m = current;
    m.counters[key] = (m.counters[key] ?? 0) + by;
  }

  ChatUsage? _chat(String? chatId) => chatId == null || chatId.isEmpty ? null : current.chats.putIfAbsent(chatId, ChatUsage.new);

  // ── Recording ──

  /// Bytes I uploaded. [original] is the size before compression: the
  /// difference is counted as saved.
  void recordSent(UsageKind kind, int bytes, {String? chatId, int? original, bool media = true, Duration? duration}) {
    if (bytes <= 0) return;
    _add('tx.${kind.name}', bytes);
    if (media && kind != UsageKind.message && kind != UsageKind.call) _add('n.mediaSent', 1);
    if (kind == UsageKind.voice && duration != null) _add('ms.voice', duration.inMilliseconds);
    if (original != null) _add('save.upload', bytesSaved(original, bytes));
    _chat(chatId)?.bytes += bytes;
    _touch();
  }

  /// A text message I sent ([bytes]: its text, plus a small allowance).
  void recordMessageSent(String chatId, {int textBytes = 0}) {
    final b = _messageBytes(textBytes);
    _add('n.msgSent', 1);
    _add('tx.message', b);
    final c = _chat(chatId);
    c?.messages += 1;
    c?.bytes += b;
    _touch();
  }

  /// Bytes downloaded to this phone.
  void recordReceived(UsageKind kind, int bytes, {String? chatId}) {
    if (bytes <= 0) return;
    _add('rx.${kind.name}', bytes);
    if (kind != UsageKind.message && kind != UsageKind.call) _add('n.mediaRecv', 1);
    _chat(chatId)?.bytes += bytes;
    _touch();
  }

  /// A download that did not happen (waiting for a tap, or for Wi-Fi).
  void recordDownloadSkipped(int bytes) {
    if (bytes <= 0) return;
    _add('save.download', bytes);
    _touch();
  }

  /// A skipped download was fetched after all (a tap): it is not saved data.
  void undoDownloadSkipped(int bytes) {
    if (bytes <= 0) return;
    final m = current;
    final left = (m.counters['save.download'] ?? 0) - bytes;
    m.counters['save.download'] = left < 0 ? 0 : left;
    _touch();
  }

  /// A call ended: minutes, and the estimated data used and saved.
  void recordCall({required Duration duration, required bool video, required int usedBytes, required int savedBytes}) {
    if (duration.inSeconds < 1) return;
    _add('ms.call', duration.inMilliseconds);
    if (video) _add('ms.videoCall', duration.inMilliseconds);
    _add('tx.call', usedBytes ~/ 2);
    _add('rx.call', usedBytes - usedBytes ~/ 2);
    _add('save.call', savedBytes);
    _touch();
  }

  /// Messages seen in a chat's live list. Only the ones newer than the last
  /// one counted for that chat (and than the meter itself) are added, so
  /// opening a chat twice, or an old backlog, adds nothing.
  void observeIncoming(String chatId, String myUid, Iterable<IncomingMessage> messages) {
    final fresh = messages
        .where((m) => m.senderId != myUid && m.createdAtMs != null)
        .toList()
      ..sort((a, b) => a.createdAtMs!.compareTo(b.createdAtMs!));
    var mark = _marks[chatId] ?? 0;
    var changed = false;
    for (final m in fresh) {
      final at = m.createdAtMs!;
      if (at <= mark || at <= _since) continue;
      mark = at;
      changed = true;
      _add('n.msgRecv', 1);
      final b = _messageBytes(m.textBytes);
      _add('rx.message', b);
      final c = _chat(chatId);
      c?.messages += 1;
      c?.bytes += b;
    }
    if (changed) {
      _marks[chatId] = mark;
      _marksDirty = true;
      _touch();
    }
  }

  // A message is its text plus the document's own overhead (ids, times, keys).
  static const messageOverheadBytes = 250;
  static int _messageBytes(int textBytes) => textBytes + messageOverheadBytes;

  /// Forget one chat's counters (when a chat is cleared from the usage screen).
  void forgetChat(String chatId) {
    for (final m in _months.values) {
      m.chats.remove(chatId);
    }
    current.chats.remove(chatId);
    _touch();
  }
}

/// What the meter needs from a received message.
class IncomingMessage {
  const IncomingMessage({required this.senderId, required this.createdAtMs, this.textBytes = 0});
  final String senderId;
  final int? createdAtMs;
  final int textBytes;
}

/// `chats/{chatId}/media/..` -> chatId, else null.
String? chatIdOfStoragePath(String path) {
  final parts = path.split('/');
  return parts.length > 2 && parts.first == 'chats' ? parts[1] : null;
}
