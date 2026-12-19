import 'local_db_common.dart';

/// Web: same API as the SQLite cache (local_db_io.dart), storing nothing.
/// Screens then paint from Firestore, whose own cache covers reloads.
class LocalDb {
  const LocalDb._();
  const LocalDb.disabled();

  static Future<LocalDb> open() async => const LocalDb._();

  List<CachedDoc> list(String owner, String coll, {int? limit}) => const [];
  CachedDoc? get(String owner, String coll, String id) => null;
  void put(String owner, String coll, String id, Map<String, dynamic> data, {int sort = 0}) {}
  void remove(String owner, String coll, String id) {}
  void replaceAll(String owner, String coll, List<({String id, Map<String, dynamic> data, int sort})> rows) {}
  void clearOwner(String owner) {}
  ({String value, int savedAt})? kvGet(String key) => null;
  void kvSet(String key, String value) {}
  void kvRemove(String key) {}
  void kvClear(String prefix) {}
}
