import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/brand_config.dart';
import '../../../core/device/device_identity.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/utils/firestore_parsing.dart';

/// RN LINK_TOKEN_TTL_MS: a link request lives 10 minutes.
const kLinkRequestTtl = Duration(minutes: 10);

/// QR payload on the new device's screen (RN LINK_QR_PATTERN).
final linkQrPattern = RegExp(r'^chitchat://link/([0-9a-f]{64})$', caseSensitive: false);

/// RN CODE_ALPHABET: no I, L, O or U, so the code is easy to read out.
const _codeAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// Local keys the RN app used for the link (useLinkedDevices.ts).
const _ownerKey = 'linked_device_owner_uid';
const _linkedIdKey = 'linked_device_id';

class LinkedDevice {
  const LinkedDevice({
    required this.id,
    required this.name,
    required this.type,
    required this.os,
    required this.platform,
    required this.isCompanion,
    required this.linkedAt,
    required this.lastActiveAt,
    this.customName,
    this.hidden = false,
  });

  factory LinkedDevice.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return LinkedDevice(
      id: d.id,
      name: (m['customName'] as String?)?.trim().isNotEmpty == true ? m['customName'] as String : (m['name'] as String?) ?? 'Unknown Device',
      customName: m['customName'] as String?,
      hidden: m['hidden'] == true,
      type: (m['type'] as String?) ?? 'phone',
      os: (m['os'] as String?) ?? '',
      platform: (m['platform'] as String?) ?? 'android',
      isCompanion: m['isCompanion'] == true,
      linkedAt: readTime(m['linkedAt']) ?? DateTime.now(),
      lastActiveAt: readTime(m['lastActiveAt']) ?? DateTime.now(),
    );
  }

  final String id;
  final String name;
  final String type;
  final String os;
  final String platform;
  final bool isCompanion;
  final DateTime linkedAt;
  final DateTime lastActiveAt;

  /// The name the owner gave it (Rename); [name] shows it in place of the device's own.
  final String? customName;

  /// Hidden from the list (still linked).
  final bool hidden;
}

class LinkRequest {
  const LinkRequest({required this.requestId, required this.displayCode});
  final String requestId;

  /// 10 characters, shown as XXXXX-XXXXX.
  final String displayCode;

  String get qrPayload => 'chitchat://link/$requestId';
  String get prettyCode => '${displayCode.substring(0, 5)}-${displayCode.substring(5)}';
}

/// Linked devices, ported from the RN useLinkedDevices hook onto the
/// Firebase callables in functions/src/devices/devices.service.ts.
class LinkedDevicesRepository {
  LinkedDevicesRepository(this._auth, this._db, this._api, this._prefs, this._brand);
  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  final FunctionsApi _api;
  final SharedPreferences _prefs;
  final BrandConfig _brand;
  final _random = Random.secure();

  CollectionReference<Map<String, dynamic>> _devices(String uid) => _db.collection('users').doc(uid).collection('linkedDevices');

  Stream<List<LinkedDevice>> watch(String uid) => _devices(uid)
      .orderBy('linkedAt')
      .snapshots()
      .map((s) => s.docs.map(LinkedDevice.fromDoc).toList());

  /// The companion's own row; null once the owner removed it.
  Stream<bool> watchStillLinked(String uid, String deviceId) =>
      _devices(uid).doc(deviceId).snapshots().map((d) => d.exists);

  String _hex(int bytes) => List.generate(bytes, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  String _code(int len) => List.generate(len, (_) => _codeAlphabet[_random.nextInt(_codeAlphabet.length)]).join();

  /// New device: temporary anonymous identity, then a link request the
  /// primary phone can claim (RN createLinkRequest).
  Future<LinkRequest> createLinkRequest() async {
    final existing = _auth.currentUser;
    if (existing == null || !existing.isAnonymous) {
      if (existing != null) await _auth.signOut();
      try {
        await _auth.signInAnonymously();
      } on FirebaseAuthException catch (e) {
        throw AppException(_anonSignInError(e), code: e.code, cause: e);
      }
    }
    final device = await describeThisDevice(_prefs);
    final request = LinkRequest(requestId: _hex(32), displayCode: _code(10));
    try {
      await _api.createDeviceLink({
        'requestId': request.requestId,
        'displayCode': request.displayCode,
        'deviceId': device.id,
        'deviceName': device.name,
        'deviceType': device.type,
        'os': device.os,
        'platform': device.platform,
        'app': _brand.appKey,
      });
    } on AppException catch (e) {
      throw AppException(
        e.code == 'unavailable'
            ? 'Could not reach the server. Check your connection and try again.'
            : 'Could not create a link request: ${e.message}',
        code: e.code,
        cause: e,
      );
    }
    return request;
  }

  /// One poll of the request (RN pollForApproval tick).
  Future<({bool expired, String? ownerUid, String? customToken})> checkLinkRequest(String requestId) async {
    final r = await _api.getDeviceLink(requestId);
    return (expired: r.expired, ownerUid: r.consumed ? r.ownerUid : null, customToken: r.customToken);
  }

  /// After approval: sign in as the owner's companion. auth.uid becomes the
  /// owner's uid and the anonymous session ends.
  Future<void> signInAsCompanion({required String ownerUid, required String customToken}) async {
    final deviceId = await stableDeviceId(_prefs);
    await _auth.signInWithCustomToken(customToken);
    await _prefs.setString(_ownerKey, ownerUid);
    await _prefs.setString(_linkedIdKey, deviceId);
  }

  /// Leaving the QR screen without linking: drop the anonymous session.
  Future<void> abandonLinkRequest() async {
    if (_auth.currentUser?.isAnonymous ?? false) await _auth.signOut();
  }

  Future<void> clearLocalLink() async {
    await _prefs.remove(_ownerKey);
    await _prefs.remove(_linkedIdKey);
  }

  // ── Primary phone ──
  /// [app] is this phone's app: a linked web browser takes its features.
  Future<void> claim(String requestId, {String? ownerName}) =>
      _api.claimDeviceLink(requestId, ownerName: ownerName, app: _brand.appKey);

  /// The request id for a typed code, or null (RN findRequestByDisplayCode).
  Future<String?> findByCode(String code) async {
    final clean = code.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if (clean.length != 10) return null;
    return _api.findDeviceLinkByCode(clean);
  }

  Future<void> remove(String deviceId) => _api.removeDevice(deviceId);
  Future<int> removeOthers(String keepDeviceId) => _api.removeOtherDevices(keepDeviceId);
  Future<void> rename(String deviceId, String name) => _api.updateLinkedDevice(deviceId, name: name);
  Future<void> setHidden(String deviceId, {required bool hidden}) => _api.updateLinkedDevice(deviceId, hidden: hidden);

  // ── Every device ──
  Future<void> registerThisDevice() async {
    final device = await describeThisDevice(_prefs);
    await _api.registerDevice(device.toRegisterJson());
  }

  Future<void> touchThisDevice() async => _api.touchDevice(await stableDeviceId(_prefs));

  static String _anonSignInError(FirebaseAuthException e) {
    if (e.code == 'admin-restricted-operation' ||
        e.code == 'operation-not-allowed' ||
        (e.message ?? '').toLowerCase().contains('restricted to administrators only')) {
      return 'Device linking is not available: anonymous sign-in is disabled for this app. '
          'An administrator must enable it in Firebase Console → Authentication → Sign-in method → Anonymous.';
    }
    if (e.code == 'network-request-failed') return 'Could not reach the sign-in service. Check your connection and try again.';
    return 'Could not start the link request. Please try again.';
  }
}

final linkedDevicesRepositoryProvider = Provider<LinkedDevicesRepository>((ref) => LinkedDevicesRepository(
      ref.watch(firebaseAuthProvider),
      ref.watch(firestoreProvider),
      ref.watch(functionsApiProvider),
      ref.watch(sharedPrefsProvider),
      ref.watch(brandProvider),
    ));

/// The signed-in account's devices, live.
final linkedDevicesProvider = StreamProvider<List<LinkedDevice>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(const []);
  return ref.watch(linkedDevicesRepositoryProvider).watch(uid);
});
