import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/data_saver/data_saver.dart';
import '../../../core/data/countries.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/utils/formatters.dart';
import '../../profile/data/profile_repository.dart';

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
  const ContactsSnapshot({
    required this.permission,
    required this.contacts,
    this.syncedAt,
    this.accountContacts = const [],
  });
  final ContactsPermission permission;
  final List<AppContact> contacts;
  final DateTime? syncedAt;

  /// Names this account saved on its phones before (users/{uid}/private/
  /// contacts): used for people this phone book does not have, so the names
  /// follow the account to another phone. This phone's own names win.
  final List<AppContact> accountContacts;

  List<AppContact> get onApp => contacts.where((c) => c.onApp).toList();
  List<AppContact> get toInvite => contacts.where((c) => !c.onApp).toList();
  Map<String, String> get namesByPhone => {
        for (final c in accountContacts) c.phone: c.name,
        for (final c in contacts) c.phone: c.name,
      };
  Map<String, String> get namesByUid => {
        for (final c in accountContacts)
          if (c.uid != null) c.uid!: c.name,
        for (final c in contacts)
          if (c.uid != null) c.uid!: c.name,
      };
}

class ContactsRepository {
  ContactsRepository(this._api, this._prefs);
  final FunctionsApi _api;
  final SharedPreferences _prefs;
  static const cacheKey = 'contacts_cache_v1';
  static const ownNameKey = 'contacts_own_name_v1';
  static const _cacheKey = cacheKey;
  static const _syncedAtKey = 'contacts_synced_at_v1';

  /// Last successful match against accounts.
  DateTime? get syncedAt {
    final ms = _prefs.getInt(_syncedAtKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<ContactsPermission> permission({bool request = false}) async {
    // Web and desktop have no phone book of their own: they show the
    // phone's ChitChat contacts (phoneContactsProvider), always available.
    if (PlatformInfo.isCompanion) return ContactsPermission.granted;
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

  /// This phone's contacts: E.164 number -> name as saved here. Read on the
  /// device only; names never go to the server.
  Future<Map<String, String>> readDevice({required String? myPhone}) async {
    final region = _regionOf(myPhone);
    final device = await FlutterContacts.getAll(properties: {ContactProperty.name, ContactProperty.phone});
    final byPhone = <String, String>{};
    var ownFound = false;
    for (final c in device) {
      final name = (c.displayName ?? '').trim();
      for (final p in c.phones) {
        final e164 = toE164(p.number, defaultCountry: region);
        if (e164 != null && e164 == myPhone && name.isNotEmpty) {
          // What I saved my own number as: my chat is "<that> (You)".
          unawaited(_prefs.setString(ownNameKey, name));
          ownFound = true;
        }
        if (e164 != null && e164 != myPhone) byPhone.putIfAbsent(e164, () => name.isEmpty ? prettyPhone(e164) : name);
      }
    }
    // Signed in with another number: the old number's saved name is not mine.
    if (!ownFound) unawaited(_prefs.remove(ownNameKey));
    return byPhone;
  }

  /// Contacts from [byPhone] (this phone's names) with who is on ChitChat
  /// taken from the last match ([known], by number).
  List<AppContact> combine(Map<String, String> byPhone, Map<String, AppContact> known) => [
        for (final e in byPhone.entries)
          AppContact(
            name: e.value,
            phone: e.key,
            uid: known[e.key]?.uid,
            photoPath: known[e.key]?.photoPath,
            about: known[e.key]?.about,
            accountType: known[e.key]?.accountType,
          ),
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  Future<void> save(List<AppContact> contacts, {bool matched = false}) async {
    await _prefs.setString(_cacheKey, jsonEncode(contacts.map((c) => c.toJson()).toList()));
    if (matched) await _prefs.setInt(_syncedAtKey, DateTime.now().millisecondsSinceEpoch);
  }

  /// Read the phone book and ask the server which numbers have accounts.
  /// The names always come from this phone; if the server cannot be reached
  /// the previous matches are kept, so names never disappear.
  Future<List<AppContact>> sync({required String? myPhone}) async {
    final byPhone = await readDevice(myPhone: myPhone);
    final known = {for (final c in cached()) c.phone: c};
    final phones = byPhone.keys.toList();
    try {
      final matched = <String, AppContact>{};
      for (var i = 0; i < phones.length; i += 1000) {
        final chunk = phones.sublist(i, (i + 1000).clamp(0, phones.length));
        for (final m in await _api.matchContacts(chunk)) {
          final phone = m['phoneNumber'] as String;
          matched[phone] = AppContact(
            name: '',
            phone: phone,
            uid: m['uid'] as String?,
            photoPath: m['photoPath'] as String?,
            about: m['about'] as String?,
            accountType: m['accountType'] as String?,
          );
        }
      }
      final contacts = combine(byPhone, matched);
      await save(contacts, matched: true);
      return contacts;
    } catch (e) {
      final contacts = combine(byPhone, known);
      await save(contacts);
      rethrow;
    }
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

/// The phone's ChitChat contacts for its linked devices (web, desktop):
/// users/{uid}/private/contacts, readable only by this account and written
/// only by the phone (firestore.rules private/{doc}). Holds the people on
/// ChitChat with the name saved for them on the phone; contacts who are not
/// on ChitChat never leave the phone.
const _publishedKey = 'contacts_published_v1';
const _maxPublished = 3000;

DocumentReference<Map<String, dynamic>> _phoneContactsDoc(FirebaseFirestore db, String uid) =>
    db.collection('users').doc(uid).collection('private').doc('contacts');

Future<void> _publishForCompanions(
  Ref ref,
  String uid,
  List<AppContact> contacts, {
  List<AppContact> earlier = const [],
}) async {
  if (PlatformInfo.isCompanion) return;
  // This phone's names, then the ones saved on this account's other phones
  // (kept, so signing in on a new phone does not lose them).
  final local = {for (final c in contacts) if (c.uid != null) c.uid!};
  final onApp = [
    for (final c in contacts)
      if (c.uid != null && c.uid != uid)
        {'uid': c.uid, 'name': c.name, 'phone': c.phone, 'photoPath': ?c.photoPath},
    for (final c in earlier)
      if (c.uid != null && c.uid != uid && !local.contains(c.uid))
        {'uid': c.uid, 'name': c.name, 'phone': c.phone, 'photoPath': ?c.photoPath},
  ].take(_maxPublished).toList();
  final encoded = jsonEncode(onApp);
  final prefs = ref.read(sharedPrefsProvider);
  final fingerprint = '$uid:${encoded.hashCode}:${onApp.length}';
  if (prefs.getString(_publishedKey) == fingerprint) return;
  try {
    await _phoneContactsDoc(ref.read(firestoreProvider), uid).set({
      'contacts': onApp,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await prefs.setString(_publishedKey, fingerprint);
  } catch (e) {
    debugPrint('[contacts] publish for linked devices failed: $e');
  }
}

/// On web and desktop: the contacts the phone published, live.
final phoneContactsProvider = StreamProvider<List<AppContact>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(const []);
  return _phoneContactsDoc(ref.watch(firestoreProvider), uid).snapshots().map((d) {
    final raw = d.data()?['contacts'];
    if (raw is! List) return const <AppContact>[];
    return [
      for (final e in raw)
        if (e is Map && e['uid'] is String && e['phone'] is String)
          AppContact(
            name: (e['name'] as String?)?.trim().isNotEmpty == true ? e['name'] as String : prettyPhone(e['phone'] as String),
            phone: e['phone'] as String,
            uid: e['uid'] as String,
            photoPath: e['photoPath'] as String?,
          ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  });
});

final contactsRepositoryProvider = Provider<ContactsRepository>(
  (ref) => ContactsRepository(ref.watch(functionsApiProvider), ref.watch(sharedPrefsProvider)),
);

/// This phone's contacts, read fresh from the phone book on every load (and
/// when the app comes back to the foreground), with who is on ChitChat from
/// the server match (at most daily in the background).
class ContactsController extends AsyncNotifier<ContactsSnapshot> {
  static const autoSyncEvery = Duration(hours: 24);

  @override
  Future<ContactsSnapshot> build() async {
    // Again after sign-in: the server match needs an unlocked session.
    final uid = ref.watch(currentUidProvider);
    // Web and desktop: the phone's ChitChat contacts, not this computer's.
    if (PlatformInfo.isCompanion) {
      final list = await ref.watch(phoneContactsProvider.future);
      return ContactsSnapshot(permission: ContactsPermission.granted, contacts: list);
    }
    final repo = ref.watch(contactsRepositoryProvider);
    final perm = await repo.permission();
    final account = uid == null ? const <AppContact>[] : await _accountContacts();
    // No access to this phone's contacts: only the names saved on this
    // account's other phones.
    if (perm != ContactsPermission.granted) {
      return ContactsSnapshot(permission: perm, contacts: const [], accountContacts: account);
    }
    final phone = ref.read(authUserProvider).value?.phoneNumber;
    final known = {for (final c in repo.cached()) c.phone: c};
    final Map<String, String> byPhone;
    try {
      byPhone = await repo.readDevice(myPhone: phone);
    } catch (_) {
      return ContactsSnapshot(
          permission: perm, contacts: known.values.toList(), syncedAt: repo.syncedAt, accountContacts: account);
    }
    final contacts = repo.combine(byPhone, known);
    await repo.save(contacts);
    if (uid != null && DataSaver.instance.backgroundSyncAllowed) unawaited(_publishForCompanions(ref, uid, contacts, earlier: account));
    final last = repo.syncedAt;
    final newNumbers = byPhone.keys.any((p) => !known.containsKey(p));
    // The master data switch waits for Wi-Fi before matching with the server.
    if (uid != null && DataSaver.instance.backgroundSyncAllowed && (last == null || newNumbers || DateTime.now().difference(last) > autoSyncEvery)) {
      Future.microtask(refresh);
    }
    return ContactsSnapshot(permission: perm, contacts: contacts, syncedAt: last, accountContacts: account);
  }

  /// The account's published contacts (see [ContactsSnapshot.accountContacts]).
  /// Read once per session; a slow or failed read does not hold up the list.
  Future<List<AppContact>> _accountContacts() async {
    try {
      return await ref
          .read(phoneContactsProvider.future)
          .timeout(const Duration(seconds: 4), onTimeout: () => const []);
    } catch (_) {
      return const [];
    }
  }

  Future<ContactsSnapshot> _sync(ContactsPermission perm) async {
    final phone = ref.read(authUserProvider).value?.phoneNumber;
    final list = await ref.read(contactsRepositoryProvider).sync(myPhone: phone);
    final uid = ref.read(currentUidProvider);
    final account = uid == null ? const <AppContact>[] : await _accountContacts();
    if (uid != null) unawaited(_publishForCompanions(ref, uid, list, earlier: account));
    return ContactsSnapshot(permission: perm, contacts: list, syncedAt: DateTime.now(), accountContacts: account);
  }

  /// Phone book again plus a server match (pull to refresh, contact added).
  Future<void> refresh() async {
    if (PlatformInfo.isCompanion) {
      ref.invalidate(phoneContactsProvider);
      return;
    }
    final repo = ref.read(contactsRepositoryProvider);
    final perm = await repo.permission();
    if (perm != ContactsPermission.granted) return;
    try {
      state = AsyncData(await _sync(perm));
    } catch (e, st) {
      // The match failed; sync() kept this phone's names with the last matches.
      final kept = repo.cached();
      state = kept.isNotEmpty || state.hasValue
          ? AsyncData(ContactsSnapshot(
              permission: perm,
              contacts: kept,
              syncedAt: repo.syncedAt,
              accountContacts: state.value?.accountContacts ?? const [],
            ))
          : AsyncError(e, st);
    }
  }

  /// Back in the foreground: pick up contacts added or renamed meanwhile.
  /// Reads the phone book only; the server is asked only for new numbers.
  void reloadDevice() => ref.invalidateSelf();

  Future<void> requestAccess() async {
    if (PlatformInfo.isCompanion) return;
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

/// Name saved in this phone's contacts for a person, if any: by account,
/// else by their number (works before the server match has run).
final savedNameProvider = Provider.family<String?, String>((ref, uid) {
  final snap = ref.watch(contactsProvider).value;
  if (snap == null) return null;
  final byUid = snap.namesByUid[uid];
  if (byUid != null) return byUid;
  final phone = ref.watch(userProfileProvider(uid).select((p) => p.value?.phoneNumber));
  return phone == null ? null : snap.namesByPhone[phone];
});
