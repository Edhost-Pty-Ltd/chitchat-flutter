import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'legacy_rn_storage.dart';
import 'shared_accounts.dart';

/// Ordinary app preferences (not secrets). Overridden in bootstrap().
final sharedPrefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError());

class LocalPrefs {
  LocalPrefs(this._p);
  final SharedPreferences _p;

  static const _terms = 'terms_accepted_version';
  static const _knownNumbers = 'known_numbers_v1';
  static const _legacyImported = 'legacy_rn_numbers_imported';
  static const _maxKnown = 10;
  static const _themeMode = 'theme_mode';
  static const _contactsExplained = 'contacts_permission_explained';
  static const _lastCountry = 'last_country_code';
  /// Which app a known number last signed into, e.g. `app:+27821234567`.
  /// A number can only be active in one app at a time (the other signs out).
  static String _appKey(String e164) => 'app:$e164';

  String? get acceptedTermsVersion => _p.getString(_terms);
  Future<void> acceptTerms(String version) => _p.setString(_terms, version);

  /// Numbers that signed in on this phone (RN known_numbers_v1), newest first.
    List<String> get knownNumbers => _p.getStringList(_knownNumbers) ?? const [];
  Future<void> rememberNumber(String e164) async {
    final next = [e164, ...knownNumbers.where((n) => n != e164)].take(_maxKnown).toList();
    await _p.setStringList(_knownNumbers, next);
    await _p.setStringList(_hiddenShared, hiddenSharedNumbers.where((n) => n != e164).toList());
    await SharedAccounts.publish(next);
  }

  /// Numbers from the other ChitChat app that I chose to forget here.
  static const _hiddenShared = 'hidden_shared_numbers_v1';
  List<String> get hiddenSharedNumbers => _p.getStringList(_hiddenShared) ?? const [];

  /// My numbers first, then the other ChitChat app's (minus forgotten ones).
  Future<List<String>> knownNumbersWithOtherApp() async {
    final mine = knownNumbers;
    final hidden = hiddenSharedNumbers.toSet();
    final other = await SharedAccounts.fromOtherApp();
    return [...mine, ...other.where((n) => !mine.contains(n) && !hidden.contains(n))].take(_maxKnown).toList();
  }

  /// Tell the other ChitChat app which numbers are signed in here.
  Future<void> publishKnownNumbers() => SharedAccounts.publish(knownNumbers);

  /// Which app [e164] last signed into on this device.
  String? lastAppForNumber(String e164) => _p.getString(_appKey(e164));
  Future<void> setLastAppForNumber(String e164, String app) => _p.setString(_appKey(e164), app);

  /// Numbers the React Native app remembered on this phone, copied in once
  /// after the update (RN services/knownNumbers.ts keeps up to 10).
  Future<void> importLegacyNumbers() async {
    if (_p.getBool(_legacyImported) ?? false) return;
    final legacy = await LegacyRnStorage.knownNumbers();
    final merged = <String>[...knownNumbers];
    for (final n in legacy) {
      if (!merged.contains(n)) merged.add(n);
    }
    await _p.setStringList(_knownNumbers, merged.take(_maxKnown).toList());
    await _p.setBool(_legacyImported, true);
  }

    Future<void> forgetNumber(String e164) async {
    final next = knownNumbers.where((n) => n != e164).toList();
    await _p.setStringList(_knownNumbers, next);
    // If the other app still has it, do not offer it again here.
    await _p.setStringList(_hiddenShared, {...hiddenSharedNumbers, e164}.toList());
    await SharedAccounts.publish(next);
  }

  /// 'system' | 'light' | 'dark'
  String get themeMode => _p.getString(_themeMode) ?? 'system';
  Future<void> setThemeMode(String mode) => _p.setString(_themeMode, mode);

  bool get contactsExplained => _p.getBool(_contactsExplained) ?? false;
  Future<void> setContactsExplained() => _p.setBool(_contactsExplained, true);

  String? get lastCountry => _p.getString(_lastCountry);
  Future<void> setLastCountry(String code) => _p.setString(_lastCountry, code);
}

final localPrefsProvider = Provider<LocalPrefs>((ref) => LocalPrefs(ref.watch(sharedPrefsProvider)));
