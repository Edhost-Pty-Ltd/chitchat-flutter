/// Web: there is no React Native install to read from.
abstract final class LegacyRnStorage {
  static Future<String?> read(String key) async => null;
  static Future<List<String>> knownNumbers() async => const [];
}
