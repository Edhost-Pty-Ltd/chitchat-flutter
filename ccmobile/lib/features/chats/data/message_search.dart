import '../../../core/storage/local_db.dart';
import '../domain/chat_models.dart';
import 'chat_archive.dart';

/// Text a search looks in: the message text or caption, and a file's name.
String searchableText(ChatMessage m) {
  final text = m.text ?? '';
  final name = m.type == MessageType.file ? (m.media?.fileName ?? '') : '';
  return name.isEmpty ? text : '$text $name'.trim();
}

/// Whether [m] can show up in search results for [uid]: not deleted, not a
/// system line, and not a view-once message (it has nothing to read).
bool isSearchable(ChatMessage m, String uid) =>
    !m.deletedForEveryone && !m.isSystem && !m.viewOnce && !m.deletedFor.contains(uid);

bool messageMatches(ChatMessage m, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return false;
  return searchableText(m).toLowerCase().contains(q);
}

/// Matches of [query] in [sources], newest first, one per message id.
/// Several lists can be given (loaded messages, then messages kept on the
/// phone): the first copy of an id wins, because it is the freshest.
List<ChatMessage> searchMessages(Iterable<Iterable<ChatMessage>> sources, String query, String uid, {int? limit}) {
  final seen = <String>{};
  final out = <ChatMessage>[];
  for (final list in sources) {
    for (final m in list) {
      if (!isSearchable(m, uid) || !messageMatches(m, query)) continue;
      if (seen.add('${m.chatId}/${m.id}')) out.add(m);
    }
  }
  out.sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
  return limit != null && out.length > limit ? out.sublist(0, limit) : out;
}

/// Messages on this phone (cached pages `msg:<chatId>` and kept messages
/// `keep:<chatId>`) that contain [query], newest first. [chatId] limits it to
/// one chat. [keptOnly]: only the messages kept by "Keep chats on this
/// phone", not the recent pages every chat caches.
List<ChatMessage> searchCachedMessages(
  LocalDb db,
  String uid,
  String query, {
  String? chatId,
  int limit = 100,
  bool keptOnly = false,
}) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  final prefixes = [
    if (!keptOnly) chatId == null ? 'msg:' : 'msg:$chatId',
    chatId == null ? 'keep:' : 'keep:$chatId',
  ];
  final rows = db.searchText(uid, prefixes, q, limit: limit * 4);
  final messages = <ChatMessage>[];
  for (final r in rows) {
    final id = r.coll.startsWith('msg:') ? r.coll.substring(4) : r.coll.substring(ChatArchive.coll('').length);
    if (chatId != null && id != chatId) continue;
    messages.add(ChatMessage.fromMap(id, r.id, r.data));
  }
  return searchMessages([messages], q, uid, limit: limit);
}

/// One line of [text] around the first match of [query], with "…" where it
/// is cut, so a long message still shows the match in a result row.
String snippetAround(String text, String query, {int before = 24, int length = 90}) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final q = query.trim().toLowerCase();
  final at = q.isEmpty ? -1 : flat.toLowerCase().indexOf(q);
  if (at <= before || flat.length <= length) {
    return flat.length <= length ? flat : '${flat.substring(0, length)}…';
  }
  final start = at - before;
  final end = (start + length).clamp(0, flat.length);
  return '…${flat.substring(start, end)}${end < flat.length ? '…' : ''}';
}
