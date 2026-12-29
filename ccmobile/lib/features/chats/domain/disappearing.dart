import 'dart:async';

import 'chat_models.dart';

/// Disappearing messages: the per-chat timer and what it does on the phone.
///
/// The timer is chats/{chatId}.disappearAfterSec. The server stamps each new
/// message with `expiresAt` and deletes it then (functions
/// cleanupDisappearingMessages); the app hides it as soon as the time passes,
/// and never keeps it in the "Keep chats on this phone" archive.

/// What the picker offers, in seconds (0 = off, only the 72 h server limit applies).
const kDisappearChoices = <int>[0, 3600, 21600, 86400];

/// "Off", "1 hour", "6 hours", "24 hours".
String disappearLabel(int seconds) => switch (seconds) {
      <= 0 => 'Off',
      3600 => '1 hour',
      _ when seconds % 3600 == 0 => '${seconds ~/ 3600} hours',
      _ => '${(seconds / 60).round()} minutes',
    };

/// A short form for tight places ("1h", "24h").
String disappearShort(int seconds) => seconds % 3600 == 0 ? '${seconds ~/ 3600}h' : '${(seconds / 60).round()}m';

/// The message has passed its expiry time.
bool isExpired(ChatMessage m, [DateTime? now]) {
  final at = m.expiresAt;
  return at != null && !at.isAfter(now ?? DateTime.now());
}

/// "Disappears in 3 h", "Disappears in 12 min"; null when it never does.
String? expiresInLabel(ChatMessage m, [DateTime? now]) {
  final at = m.expiresAt;
  if (at == null) return null;
  final left = at.difference(now ?? DateTime.now());
  if (left.isNegative) return 'Disappearing';
  if (left.inHours >= 1) return 'Disappears in ${left.inHours} h';
  return 'Disappears in ${left.inMinutes.clamp(1, 59)} min';
}

/// Drops messages once their expiresAt passes, also while the chat stays open:
/// every list is filtered on arrival and again when the next expiry is due.
Stream<List<ChatMessage>> hideExpired(Stream<List<ChatMessage>> source, {DateTime Function()? clock}) {
  final now = clock ?? DateTime.now;
  late final StreamController<List<ChatMessage>> out;
  StreamSubscription<List<ChatMessage>>? sub;
  Timer? timer;
  var latest = const <ChatMessage>[];
  void emit() {
    timer?.cancel();
    final t = now();
    out.add(latest.where((m) => !isExpired(m, t)).toList());
    DateTime? next;
    for (final m in latest) {
      final at = m.expiresAt;
      if (at != null && at.isAfter(t) && (next == null || at.isBefore(next))) next = at;
    }
    if (next != null) {
      // Timers cannot be very long; the next list or timer re-checks anyway.
      final wait = next.difference(t) + const Duration(milliseconds: 200);
      timer = Timer(wait > const Duration(hours: 1) ? const Duration(hours: 1) : wait, emit);
    }
  }

  out = StreamController<List<ChatMessage>>(
    onListen: () {
      sub = source.listen(
        (v) {
          latest = v;
          emit();
        },
        onError: out.addError,
        onDone: () {
          timer?.cancel();
          out.close();
        },
      );
    },
    onPause: () => sub?.pause(),
    onResume: () => sub?.resume(),
    onCancel: () async {
      timer?.cancel();
      await sub?.cancel();
    },
  );
  return out.stream;
}
