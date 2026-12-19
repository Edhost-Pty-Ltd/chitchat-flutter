import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/data/countries.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/utils/formatters.dart';

class AppContact {
  const AppContact({required this.name, required this.phone, this.uid, this.photoPath, this.about, this.accountType});
  /// Name as saved in the phone book.
  final String name;
  /// E.164.
  final String phone;
  /// Set when this person has an account.
  final String? uid;
  final String? photoPath;
  final String? about;
  final String? accountType;
  bool get onApp => uid != null;

  Map<String, dynamic> toJson() =>
      {'name': name, 'phone': phone, 'uid': uid, 'photoPath': photoPath, 'about': about, 'accountType': accountType};
  factory AppContact.fromJson(Map<String, dynamic> j) => AppContact(
        name: j['name'] as String,
        phone: j['phone'] as String,
        uid: j['uid'] as String?,
        photoPath: j['photoPath'] as String?,
        about: j['about'] as String?,
        accountType: j['accountType'] as String?,
      );
}

enum ContactsPermission { granted, denied, permanentlyDenied }

class ContactsSnapshot {
  const ContactsSnapshot({required this.permission, required this.contacts, this.syncedAt});
  final ContactsPermission permission;
  final List<AppContact> contacts;
  final DateTime? syncedAt;

  List<AppContact> get onApp => contacts.where((c) => c.onApp).toList();
  List<AppContact> get toInvite => contacts.where((c) => !c.onApp).toList();
  Map<String, String> get namesByPhone => {for (final c in contacts) c.phone: c.name};
  Map<String, String> get namesByUid => {for (final c in contacts) if (c.uid != null) c.uid!: c.name};
}

class ContactsRepository {
  ContactsRepository(this._api, this._prefs);
  final FunctionsApi _api;
  final SharedPreferences _prefs;
  static const cacheKey = 'contacts_cache_v1';
  static const _cacheKey = cacheKey;
  static const _syncedAtKey = 'contacts_synced_at_v1';

  /// Last successful match against accounts.
  DateTime? get syncedAt {
    final ms = _prefs.getInt(_syncedAtKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<ContactsPermission> permission({bool request = false}) async {
    // A browser has no phone book: people show by their number / profile.
    if (kIsWeb) return ContactsPermission.permanentlyDenied;
    final status = request
        ? await FlutterContacts.permissions.request(PermissionType.read)
        : await FlutterContacts.permissions.check(PermissionType.read);
    return switch (status) {
      PermissionStatus.granted || PermissionStatus.limited => ContactsPermission.granted,
      PermissionStatus.permanentlyDenied || PermissionStatus.restricted => ContactsPermission.permanentlyDenied,
      _ => ContactsPermission.denied,
    };
  }

  Future<void> openSettings() => FlutterContacts.permissions.openSettings();

  List<AppContact> cached() {
    final raw = _prefs.getString(_cacheKey);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List).map((e) => AppContact.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Read the phone book, match it against accounts, cache the result.
  Future<List<AppContact>> sync({required String? myPhone}) async {
    final region = _regionOf(myPhone);
    final device = await FlutterContacts.getAll(properties: {ContactProperty.name, ContactProperty.phone});
    final byPhone = <String, String>{};
    for (final c in device) {
      final name = (c.displayName ?? '').trim();
      for (final p in c.phones) {
        final e164 = toE164(p.number, defaultCountry: region);
        if (e164 != null && e164 != myPhone) byPhone.putIfAbsent(e164, () => name.isEmpty ? prettyPhone(e164) : name);
      }
    }
    final phones = byPhone.keys.toList();
    final matches = <String, Map<String, dynamic>>{};
    for (var i = 0; i < phones.length; i += 1000) {
      final chunk = phones.sublist(i, (i + 1000).clamp(0, phones.length));
      for (final m in await _api.matchContacts(chunk)) {
        matches[m['phoneNumber'] as String] = m;
      }
    }
    final contacts = [
      for (final e in byPhone.entries)
        AppContact(
          name: e.value,
          phone: e.key,
          uid: matches[e.key]?['uid'] as String?,
          photoPath: matches[e.key]?['photoPath'] as String?,
          about: matches[e.key]?['about'] as String?,
          accountType: matches[e.key]?['accountType'] as String?,
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    await _prefs.setString(_cacheKey, jsonEncode(contacts.map((c) => c.toJson()).toList()));
    await _prefs.setInt(_syncedAtKey, DateTime.now().millisecondsSinceEpoch);
    return contacts;
  }

  String _regionOf(String? e164) {
    if (e164 == null) return kDefaultCountryCode;
    try {
      return PhoneNumber.parse(e164).isoCode.name;
    } catch (_) {
      return kDefaultCountryCode;
    }
  }
}

final contactsRepositoryProvider = Provider<ContactsRepository>(
  (ref) => ContactsRepository(ref.watch(functionsApiProvider), ref.watch(sharedPrefsProvider)),
);

/// Contacts with a cached first paint and a background sync.
class ContactsController extends AsyncNotifier<ContactsSnapshot> {
  static const autoSyncEvery = Duration(hours: 24);

  @override
  Future<ContactsSnapshot> build() async {
    final repo = ref.watch(contactsRepositoryProvider);
    final perm = await repo.permission();
    final cached = repo.cached();
    if (perm != ContactsPermission.granted) {
      return ContactsSnapshot(permission: perm, contacts: cached);
    }
    if (cached.isNotEmpty) {
      // matchContacts reads one account per number, so the automatic
      // background match runs at most once a day. Pull to refresh (and adding
      // a contact) still match straight away.
      final last = repo.syncedAt;
      if (last == null || DateTime.now().difference(last) > autoSyncEvery) Future.microtask(refresh);
      return ContactsSnapshot(permission: perm, contacts: cached, syncedAt: last);
    }
    return _sync(perm);
  }

  Future<ContactsSnapshot> _sync(ContactsPermission perm) async {
    final phone = ref.read(authUserProvider).value?.phoneNumber;
    final list = await ref.read(contactsRepositoryProvider).sync(myPhone: phone);
    return ContactsSnapshot(permission: perm, contacts: list, syncedAt: DateTime.now());
  }

  Future<void> refresh() async {
    final perm = await ref.read(contactsRepositoryProvider).permission();
    if (perm != ContactsPermission.granted) return;
    try {
      state = AsyncData(await _sync(perm));
    } catch (e, st) {
      if (!state.hasValue) state = AsyncError(e, st);
    }
  }

  Future<void> requestAccess() async {
    await ref.read(localPrefsProvider).setContactsExplained();
    final perm = await ref.read(contactsRepositoryProvider).permission(request: true);
    if (perm == ContactsPermission.granted) {
      state = const AsyncLoading();
      state = await AsyncValue.guard(() => _sync(perm));
    } else {
      state = AsyncData(ContactsSnapshot(permission: perm, contacts: const []));
    }
  }
}

final contactsProvider = AsyncNotifierProvider<ContactsController, ContactsSnapshot>(ContactsController.new);

/// Phone-book name for a uid, if I saved them.
final savedNameProvider = Provider.family<String?, String>(
  (ref, uid) => ref.watch(contactsProvider).value?.namesByUid[uid],
);
