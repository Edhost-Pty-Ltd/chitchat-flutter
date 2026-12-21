import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/cached_stream.dart';
import '../../calls/providers/call_controller.dart';
import '../../profile/data/profile_repository.dart';
import '../data/chat_repository.dart';
import '../data/presence_service.dart';
import '../domain/chat_models.dart';

/// The chat list (live). Pinned first, then most recent.
final inboxProvider = StreamProvider<List<InboxEntry>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(chatRepositoryProvider).watchInbox(uid).map((list) {
    final sorted = [...list]
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0));
      });
    return sorted;
  });
});

/// Total unread across non-archived, non-muted chats (tab badge).
final totalUnreadProvider = Provider<int>((ref) {
  final list = ref.watch(inboxProvider).value ?? const [];
  return list.where((e) => !e.archived && !e.isMuted).fold(0, (sum, e) => sum + e.unreadCount);
});

/// How long a chat's listeners stay open after its screen closes. Coming
/// back within this time costs no reads; after it the listener is released
/// (before, every chat opened stayed subscribed until the app was killed).
const kChatKeepAlive = Duration(minutes: 10);

/// One chat's inbox row. Taken from the chat list when it is there (no extra
/// read); a separate listener only for chats outside it (hidden ones).
final inboxEntryProvider = Provider.autoDispose.family<AsyncValue<InboxEntry?>, String>((ref, chatId) {
  final inbox = ref.watch(inboxProvider);
  if (!inbox.hasValue) {
    return inbox.hasError ? AsyncError(inbox.error!, inbox.stackTrace ?? StackTrace.current) : const AsyncLoading();
  }
  final hit = inbox.value!.where((e) => e.chatId == chatId).firstOrNull;
  if (hit != null) return AsyncData(hit);
  return ref.watch(_inboxEntryDocProvider(chatId));
});

final _inboxEntryDocProvider = StreamProvider.autoDispose.family<InboxEntry?, String>((ref, chatId) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  cacheFor(ref, kChatKeepAlive);
  return ref.watch(chatRepositoryProvider).watchInboxEntry(uid, chatId);
});

final chatInfoProvider = StreamProvider.autoDispose.family<ChatInfo?, String>((ref, chatId) {
  cacheFor(ref, kChatKeepAlive);
  return ref.watch(chatRepositoryProvider).watchChat(chatId);
});

/// Page size for a chat's message window (grows as the user scrolls up).
class MessageWindow extends Notifier<int> {
  MessageWindow(this.chatId);
  final String chatId;
  static const page = 50;

  /// Firestore refuses a query limit above 10000.
  static const max = 10000;

  /// Messages the last snapshot returned (before filtering).
  int _loaded = 0;

  @override
  int build() => page;

  void loaded(int count) => _loaded = count;

  /// One more page, only once the current one has arrived and was full:
  /// fewer than the limit means there is nothing older. Before, every scroll
  /// event at the top added a page, and the limit passed 10000.
  void loadMore() {
    if (_loaded < state || state >= max) return;
    state = (state + page).clamp(page, max);
  }
}

final messageWindowProvider = NotifierProvider.autoDispose.family<MessageWindow, int, String>(MessageWindow.new);

/// Messages I am allowed to see, newest first: drops "deleted for me",
/// everything before my "clear chat" time, and incoming messages from people
/// I blocked.
final messagesProvider = StreamProvider.autoDispose.family<List<ChatMessage>, String>((ref, chatId) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  cacheFor(ref, kChatKeepAlive);
  final limit = ref.watch(messageWindowProvider(chatId));
  final clearedAt = ref.watch(inboxEntryProvider(chatId).select((e) => e.value?.clearedAt));
  final blocked = ref.watch(blockedIdsProvider);
  final window = ref.read(messageWindowProvider(chatId).notifier);
  return ref.watch(chatRepositoryProvider).watchMessages(chatId, limit: limit).map((list) {
    window.loaded(list.length);
    return list
            .where((m) => !m.deletedFor.contains(uid))
            .where((m) => clearedAt == null || m.createdAt == null || m.createdAt!.isAfter(clearedAt))
            .where((m) => m.senderId == uid || !blocked.contains(m.senderId))
            .toList();
  });
});

final typingProvider = StreamProvider.autoDispose.family<Set<String>, String>((ref, chatId) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(presenceServiceProvider).watchTyping(chatId, uid);
});
/// Who is recording a voice message in a chat ("recording audio...").
final recordingProvider = StreamProvider.autoDispose.family<Set<String>, String>((ref, chatId) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(presenceServiceProvider).watchRecording(chatId, uid);
});

// ── Uploads in progress (shown as bubbles until the message exists) ──
class PendingUpload {
  const PendingUpload({
    required this.id,
    required this.chatId,
    required this.file,
    required this.type,
    this.caption,
    this.fileName,
    this.durationMs,
    this.waveform,
    this.replyTo,
    this.statusReply,
    this.viewOnce = false,
    this.albumId,
    this.progress = 0,
    this.error,
    this.done = false,
  });
  final String id;
  final String chatId;
  final File file;
  final MessageType type;
  final String? caption;
  final String? fileName;
  final int? durationMs;
  final List<double>? waveform;
  final ChatMessage? replyTo;
  final Map<String, dynamic>? statusReply;
  final bool viewOnce;
  final String? albumId;
  final double progress;
  final String? error;

  /// Sent, but kept until the rest of its album is sent too, so the album
  /// shows as one grid while it uploads.
  final bool done;
  PendingUpload copyWith({double? progress, String? error, bool clearError = false, bool? done}) => PendingUpload(
        id: id,
        chatId: chatId,
        file: file,
        type: type,
        caption: caption,
        fileName: fileName,
        durationMs: durationMs,
        waveform: waveform,
        replyTo: replyTo,
        statusReply: statusReply,
        viewOnce: viewOnce,
        albumId: albumId,
        progress: progress ?? this.progress,
        error: clearError ? null : (error ?? this.error),
        done: done ?? this.done,
      );
}

class UploadQueue extends Notifier<List<PendingUpload>> {
  @override
  List<PendingUpload> build() => const [];

  Future<void> enqueue({
    required String chatId,
    required File file,
    required MessageType type,
    String? caption,
    String? fileName,
    int? durationMs,
    List<double>? waveform,
    ChatMessage? replyTo,
    Map<String, dynamic>? statusReply,
    bool viewOnce = false,
    String? albumId,
  }) async {
    final item = PendingUpload(
      id: const Uuid().v4(),
      chatId: chatId,
      file: file,
      type: type,
      caption: caption,
      fileName: fileName,
      durationMs: durationMs,
      waveform: waveform,
      replyTo: replyTo,
      statusReply: statusReply,
      viewOnce: viewOnce,
      albumId: albumId,
    );
    state = [...state, item];
    await _run(item);
  }

  Future<void> retry(String id) async {
    final item = state.firstWhere((u) => u.id == id);
    _update(id, (u) => u.copyWith(progress: 0, clearError: true));
    await _run(item);
  }

  void cancel(String id) {
    final album = state.where((u) => u.id == id).firstOrNull?.albumId;
    state = state.where((u) => u.id != id).toList();
    if (album != null) _closeAlbum(album);
  }
  /// Every item of the album sent: the queue lets go of them all at once
  /// (the messages are already in the chat).
  void _closeAlbum(String album) {
    final rest = state.where((u) => u.albumId == album);
    if (rest.every((u) => u.done)) state = state.where((u) => u.albumId != album).toList();
  }

  void _update(String id, PendingUpload Function(PendingUpload) f) =>
      state = [for (final u in state) u.id == id ? f(u) : u];

  Future<void> _run(PendingUpload item) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    try {
      await ref.read(chatRepositoryProvider).sendMedia(
            item.chatId,
            uid,
            file: item.file,
            type: item.type,
            caption: item.caption,
            fileName: item.fileName,
            durationMs: item.durationMs,
            waveform: item.waveform,
            replyTo: item.replyTo,
            statusReply: item.statusReply,
            viewOnce: item.viewOnce,
            albumId: item.albumId,
            onProgress: (p) => _update(item.id, (u) => u.copyWith(progress: p)),
          );
      if (item.albumId == null) {
        cancel(item.id);
      } else {
        _update(item.id, (u) => u.copyWith(progress: 1, done: true));
        _closeAlbum(item.albumId!);
      }
    } catch (e) {
      _update(item.id, (u) => u.copyWith(error: AppException.from(e).message));
    }
  }
}

final uploadQueueProvider = NotifierProvider<UploadQueue, List<PendingUpload>>(UploadQueue.new);

/// The pinned message shown under the chat header.
final pinnedMessageProvider = StreamProvider.autoDispose.family<ChatMessage?, String>(
  (ref, chatId) => ref.watch(chatRepositoryProvider).watchPinned(chatId),
);

/// Task lists in a chat that have not ended (pinned bar at the top).
final activeTasksProvider = StreamProvider.autoDispose.family<List<ChatMessage>, String>(
  (ref, chatId) => ref.watch(chatRepositoryProvider).watchActiveTasks(chatId),
);
// ── Desktop master-detail ──
/// The chat opened in the wide layout's detail pane (null: show the
/// placeholder). Narrow screens keep pushing the chat route instead.
final selectedChatProvider = StateProvider<String?>((ref) => null);

// ── Active call helpers ──
/// The running call session when it is with [otherUid], else null. Drives
/// the green "Voice call • In call" chat-list subtitle and call bubbles.
final activeCallWithProvider = Provider.family<CallSession?, String>((ref, otherUid) {
  final s = ref.watch(callControllerProvider);
  return s != null && s.live && s.otherUid == otherUid ? s : null;
});
