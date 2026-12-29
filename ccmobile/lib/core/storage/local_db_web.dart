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
  List<CachedDoc> listBefore(String owner, String coll, int before, {int limit = 50}) => const [];
  void putAll(String owner, String coll, List<({String id, Map<String, dynamic> data, int sort})> rows) {}
  List<({String coll, String id, Map<String, dynamic> data, int sort})> searchText(
    String owner,
    List<String> prefixes,
    String text, {
    int limit = 200,
  }) =>
      const [];
  int countPrefix(String owner, String prefix) => 0;
  List<({String coll, String id, Map<String, dynamic> data, int sort})> listPrefix(String owner, String prefix) => const [];
  Map<String, ({int rows, int bytes})> sizeByColl(String owner, String prefix) => const {};
  void clearPrefix(String owner, String prefix) {}
  ({String value, int savedAt})? kvGet(String key) => null;
  void kvSet(String key, String value) {}
  void kvRemove(String key) {}
  void kvClear(String prefix) {}
}
