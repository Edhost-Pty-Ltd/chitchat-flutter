import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'local_db.dart';

/// Builds a model from a document id and its data.
typedef DocDecoder<T> = T Function(String id, Map<String, dynamic> data, {bool pending});

/// A Firestore query that paints from the SQLite cache first.
///
/// 1. On listen, the cached rows (if any) are emitted straight away.
/// 2. The live listener follows. Firestore's own offline cache may answer
///    first; an empty answer from it is ignored while SQLite has rows, so the
///    list does not blank out on a cold start.
/// 3. Server results (not local cache) are written back, debounced, so a
///    burst of updates costs one SQLite transaction.
///
/// When the listener fails (offline, or permission lost) and rows are cached,
/// the cached rows stay on screen instead of an error.
Stream<List<T>> cachedQuery<T>({
  required LocalDb db,
  required String owner,
  required String coll,
  required Query<Map<String, dynamic>> query,
  required DocDecoder<T> decode,
  int Function(Map<String, dynamic> data)? sortKey,
  int? cacheLimit,
  bool includeMetadataChanges = false,
  void Function(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs)? onServer,
}) {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;
  Timer? debounce;
  void Function()? pendingWrite;
  late final StreamController<List<T>> out;

  void flush() {
    debounce?.cancel();
    debounce = null;
    final w = pendingWrite;
    pendingWrite = null;
    w?.call();
  }

  out = StreamController<List<T>>(
    onListen: () {
      final cached = db.list(owner, coll, limit: cacheLimit);
      var hasCache = cached.isNotEmpty;
      if (hasCache) out.add([for (final d in cached) decode(d.id, d.data)]);

      sub = query.snapshots(includeMetadataChanges: includeMetadataChanges).listen(
        (q) {
          final fromCache = q.metadata.isFromCache;
          if (fromCache && q.docs.isEmpty && hasCache) return;
          out.add([for (final d in q.docs) decode(d.id, d.data(), pending: d.metadata.hasPendingWrites)]);
          if (fromCache) return;
          onServer?.call(q.docs);
          hasCache = true;
          final rows = [
            for (final d in q.docs.take(cacheLimit ?? q.docs.length))
              if (!d.metadata.hasPendingWrites)
                (id: d.id, data: jsonSafeMap(d.data()), sort: sortKey?.call(d.data()) ?? 0),
          ];
          pendingWrite = () => db.replaceAll(owner, coll, rows);
          debounce?.cancel();
          debounce = Timer(const Duration(milliseconds: 800), flush);
        },
        onError: (Object e, StackTrace st) {
          if (!hasCache) out.addError(e, st);
        },
      );
    },
    onCancel: () async {
      flush();
      await sub?.cancel();
      sub = null;
    },
  );
  return out.stream;
}

/// A single Firestore document, cache-first (same rules as [cachedQuery]).
Stream<T?> cachedDoc<T>({
  required LocalDb db,
  required String owner,
  required String coll,
  required DocumentReference<Map<String, dynamic>> ref,
  required DocDecoder<T> decode,
}) {
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? sub;
  late final StreamController<T?> out;
  out = StreamController<T?>(
    onListen: () {
      final cached = db.get(owner, coll, ref.id);
      var hasCache = cached != null;
      if (cached != null) out.add(decode(cached.id, cached.data));
      sub = ref.snapshots().listen(
        (s) {
          final fromCache = s.metadata.isFromCache;
          if (fromCache && !s.exists && hasCache) return;
          out.add(s.exists ? decode(s.id, s.data()!, pending: s.metadata.hasPendingWrites) : null);
          if (fromCache) return;
          if (s.exists) {
            db.put(owner, coll, s.id, jsonSafeMap(s.data()!));
            hasCache = true;
          } else {
            db.remove(owner, coll, s.id);
            hasCache = false;
          }
        },
        onError: (Object e, StackTrace st) {
          if (!hasCache) out.addError(e, st);
        },
      );
    },
    onCancel: () async {
      await sub?.cancel();
      sub = null;
    },
  );
  return out.stream;
}

/// Keep an autoDispose provider (and its listener) alive for [duration]
/// after the last widget stops watching it. Going back to a chat within that
/// time costs no new reads; after it, the Firestore listener is released.
void cacheFor(Ref ref, Duration duration) {
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() {
    timer?.cancel();
    timer = Timer(duration, link.close);
  });
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());
}
