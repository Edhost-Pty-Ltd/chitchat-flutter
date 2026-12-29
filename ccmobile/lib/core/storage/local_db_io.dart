import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'local_db_common.dart';

/// On-device SQLite copy of what the user last saw (chat list, messages,
/// chat info, profiles, call history) plus a small key-value store.
///
/// Screens paint from here first, so they open instantly and work offline;
/// the live Firestore listeners then update it. Rows are scoped by `owner`
/// (the signed-in uid) and removed on sign-out.
///
/// sqlite3 is synchronous; every query here is a few small rows, well under
/// a millisecond, so it runs on the UI isolate.
class LocalDb {
  LocalDb._(this._db);
  final Database? _db;

  /// A cache that stores nothing (when the file cannot be opened, and in tests).
  LocalDb.disabled() : _db = null;

  static Future<LocalDb> open() async {
    try {
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      final db = sqlite3.open('${dir.path}${Platform.pathSeparator}chitchat_cache.db');
      db.execute('PRAGMA journal_mode=WAL');
      db.execute('PRAGMA synchronous=NORMAL');
      db.execute('''
        CREATE TABLE IF NOT EXISTS docs(
          owner TEXT NOT NULL,
          coll TEXT NOT NULL,
          id TEXT NOT NULL,
          data TEXT NOT NULL,
          sort INTEGER NOT NULL DEFAULT 0,
          saved_at INTEGER NOT NULL,
          PRIMARY KEY(owner, coll, id)
        ) WITHOUT ROWID''');
      db.execute('CREATE INDEX IF NOT EXISTS docs_by_sort ON docs(owner, coll, sort DESC)');
      db.execute('''
        CREATE TABLE IF NOT EXISTS kv(
          k TEXT PRIMARY KEY,
          v TEXT NOT NULL,
          saved_at INTEGER NOT NULL
        ) WITHOUT ROWID''');
      return LocalDb._(db);
    } catch (e) {
      // The app still works without the cache, only slower to first paint.
      debugPrint('[local_db] disabled: $e');
      return LocalDb.disabled();
    }
  }

  static int get _now => DateTime.now().millisecondsSinceEpoch;

  T _guard<T>(T fallback, T Function(Database db) body) {
    final db = _db;
    if (db == null) return fallback;
    try {
      return body(db);
    } catch (e) {
      debugPrint('[local_db] $e');
      return fallback;
    }
  }

  // ── Documents ──
  List<CachedDoc> list(String owner, String coll, {int? limit}) => _guard(const [], (db) {
        final rows = db.select(
          'SELECT id, data, saved_at FROM docs WHERE owner = ? AND coll = ? ORDER BY sort DESC LIMIT ?',
          [owner, coll, limit ?? -1],
        );
        return [
          for (final r in rows)
            CachedDoc(r['id'] as String, _decode(r['data'] as String), r['saved_at'] as int),
        ];
      });

  CachedDoc? get(String owner, String coll, String id) => _guard(null, (db) {
        final rows = db.select('SELECT data, saved_at FROM docs WHERE owner = ? AND coll = ? AND id = ?', [owner, coll, id]);
        if (rows.isEmpty) return null;
        return CachedDoc(id, _decode(rows.first['data'] as String), rows.first['saved_at'] as int);
      });

  void put(String owner, String coll, String id, Map<String, dynamic> data, {int sort = 0}) => _guard(null, (db) {
        db.execute(
          'INSERT OR REPLACE INTO docs(owner, coll, id, data, sort, saved_at) VALUES (?, ?, ?, ?, ?, ?)',
          [owner, coll, id, jsonEncode(data), sort, _now],
        );
      });

  void remove(String owner, String coll, String id) =>
      _guard(null, (db) => db.execute('DELETE FROM docs WHERE owner = ? AND coll = ? AND id = ?', [owner, coll, id]));

  /// Replace a whole collection (one query result) in a single transaction.
  void replaceAll(String owner, String coll, List<({String id, Map<String, dynamic> data, int sort})> rows) =>
      _guard(null, (db) {
        db.execute('BEGIN');
        try {
          db.execute('DELETE FROM docs WHERE owner = ? AND coll = ?', [owner, coll]);
          final stmt = db.prepare('INSERT OR REPLACE INTO docs(owner, coll, id, data, sort, saved_at) VALUES (?, ?, ?, ?, ?, ?)');
          final now = _now;
          for (final r in rows) {
            stmt.execute([owner, coll, r.id, jsonEncode(r.data), r.sort, now]);
          }
          stmt.close();
          db.execute('COMMIT');
        } catch (_) {
          db.execute('ROLLBACK');
          rethrow;
        }
      });

  /// Rows of [coll] with sort below [before], highest first.
  List<CachedDoc> listBefore(String owner, String coll, int before, {int limit = 50}) => _guard(const [], (db) {
        final rows = db.select(
          'SELECT id, data, saved_at FROM docs WHERE owner = ? AND coll = ? AND sort < ? ORDER BY sort DESC LIMIT ?',
          [owner, coll, before, limit],
        );
        return [
          for (final r in rows)
            CachedDoc(r['id'] as String, _decode(r['data'] as String), r['saved_at'] as int),
        ];
      });

  /// Insert or update [rows] in one transaction (other rows stay).
  void putAll(String owner, String coll, List<({String id, Map<String, dynamic> data, int sort})> rows) =>
      _guard(null, (db) {
        if (rows.isEmpty) return;
        db.execute('BEGIN');
        try {
          final stmt = db.prepare('INSERT OR REPLACE INTO docs(owner, coll, id, data, sort, saved_at) VALUES (?, ?, ?, ?, ?, ?)');
          final now = _now;
          for (final r in rows) {
            stmt.execute([owner, coll, r.id, jsonEncode(r.data), r.sort, now]);
          }
          stmt.close();
          db.execute('COMMIT');
        } catch (_) {
          db.execute('ROLLBACK');
          rethrow;
        }
      });

  /// Every row of [owner] in collections starting with [prefix] (backups).
  List<({String coll, String id, Map<String, dynamic> data, int sort})> listPrefix(String owner, String prefix) =>
      _guard(const [], (db) {
        final rows = db.select(
          "SELECT coll, id, data, sort FROM docs WHERE owner = ? AND coll LIKE ? ESCAPE '\\'",
          [owner, '${_escapeLike(prefix)}%'],
        );
        return [
          for (final r in rows)
            (coll: r['coll'] as String, id: r['id'] as String, data: _decode(r['data'] as String), sort: r['sort'] as int),
        ];
      });

  /// Rows of [owner] in collections starting with any of [prefixes] whose
  /// JSON contains [text] (any case for ASCII), newest first. A coarse
  /// pre-filter: callers check the field they mean. At most [limit] rows.
  List<({String coll, String id, Map<String, dynamic> data, int sort})> searchText(
    String owner,
    List<String> prefixes,
    String text, {
    int limit = 200,
  }) =>
      _guard(const [], (db) {
        final needle = text.trim();
        if (needle.isEmpty || prefixes.isEmpty) return const [];
        final where = List.filled(prefixes.length, "coll LIKE ? ESCAPE '\\'").join(' OR ');
        final rows = db.select(
          "SELECT coll, id, data, sort FROM docs WHERE owner = ? AND ($where) AND data LIKE ? ESCAPE '\\' ORDER BY sort DESC LIMIT ?",
          [owner, for (final p in prefixes) '${_escapeLike(p)}%', '%${_escapeLike(needle)}%', limit],
        );
        return [
          for (final r in rows)
            (coll: r['coll'] as String, id: r['id'] as String, data: _decode(r['data'] as String), sort: r['sort'] as int),
        ];
      });
  /// How many rows [owner] has in collections starting with [prefix].
  int countPrefix(String owner, String prefix) => _guard(0, (db) {
        final rows = db.select(
          "SELECT COUNT(*) AS n FROM docs WHERE owner = ? AND coll LIKE ? ESCAPE '\\'",
          [owner, '${_escapeLike(prefix)}%'],
        );
        return rows.first['n'] as int;
      });

  /// Rows and bytes per collection for [owner], collections starting with [prefix].
  Map<String, ({int rows, int bytes})> sizeByColl(String owner, String prefix) => _guard(const {}, (db) {
        final rows = db.select(
          "SELECT coll, COUNT(*) AS n, SUM(LENGTH(data)) AS b FROM docs WHERE owner = ? AND coll LIKE ? ESCAPE '\\' GROUP BY coll",
          [owner, '${_escapeLike(prefix)}%'],
        );
        return {
          for (final r in rows) r['coll'] as String: (rows: r['n'] as int, bytes: (r['b'] as int?) ?? 0),
        };
      });

  /// Removes [owner]'s collections starting with [prefix].
  void clearPrefix(String owner, String prefix) => _guard(null, (db) => db.execute(
        "DELETE FROM docs WHERE owner = ? AND coll LIKE ? ESCAPE '\\'",
        [owner, '${_escapeLike(prefix)}%'],
      ));

  /// Everything cached for [owner] (sign-out).
  void clearOwner(String owner) => _guard(null, (db) => db.execute('DELETE FROM docs WHERE owner = ?', [owner]));

  // ── Key-value ──
  ({String value, int savedAt})? kvGet(String key) => _guard(null, (db) {
        final rows = db.select('SELECT v, saved_at FROM kv WHERE k = ?', [key]);
        if (rows.isEmpty) return null;
        return (value: rows.first['v'] as String, savedAt: rows.first['saved_at'] as int);
      });

  void kvSet(String key, String value) =>
      _guard(null, (db) => db.execute('INSERT OR REPLACE INTO kv(k, v, saved_at) VALUES (?, ?, ?)', [key, value, _now]));

  void kvRemove(String key) => _guard(null, (db) => db.execute('DELETE FROM kv WHERE k = ?', [key]));

  /// Removes every key starting with [prefix].
  void kvClear(String prefix) =>
      _guard(null, (db) => db.execute("DELETE FROM kv WHERE k LIKE ? ESCAPE '\\'", ['${_escapeLike(prefix)}%']));

  static String _escapeLike(String s) => s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

  static Map<String, dynamic> _decode(String s) => Map<String, dynamic>.from(jsonDecode(s) as Map);
}

