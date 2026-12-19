import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/utils/formatters.dart';
import '../../contacts/data/contacts_repository.dart';

/// What to show for an incoming caller: the name saved in the user's phone
/// book, otherwise the caller's phone number. The account's own display name
/// (for example a business name) is only used when no number is known.
///
/// Reads the cached contacts straight from preferences so it also works in
/// the background push isolate, where no providers exist.
Future<String> callerLabel({
  required String? phone,
  String? uid,
  required String fallback,
}) async {
  final number = (phone ?? '').trim();
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the cache is written by the main isolate
    final raw = prefs.getString(ContactsRepository.cacheKey);
    if (raw != null) {
      for (final e in jsonDecode(raw) as List) {
        final c = Map<String, dynamic>.from(e as Map);
        final matches =
            (number.isNotEmpty && c['phone'] == number) ||
            (uid != null && uid.isNotEmpty && c['uid'] == uid);
        final name = (c['name'] as String?)?.trim() ?? '';
        if (matches && name.isNotEmpty) return name;
      }
    }
  } catch (_) {
    // No cache: fall through to the number.
  }
  return number.isNotEmpty ? prettyPhone(number) : fallback;
}
