import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/device/device_identity.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/utils/firestore_parsing.dart';

/// What the app may know about two-step verification (users/{uid}/security/state,
/// written by functions only). The PIN itself never leaves the server.
class SecurityState {
  const SecurityState({
    this.twoStepEnabled = false,
    this.recoveryEmail,
    this.recoveryEmailVerified = false,
    this.verificationStatus,
    this.twoStepResetAt,
  });

  factory SecurityState.fromMap(Map<String, dynamic>? m) => SecurityState(
        twoStepEnabled: m?['twoStepEnabled'] == true,
        recoveryEmail: readString(m?['recoveryEmail']),
        recoveryEmailVerified: m?['recoveryEmailVerified'] == true,
        verificationStatus: readString(m?['verificationStatus']),
        twoStepResetAt: readTime(m?['twoStepResetAt']),
      );

  final bool twoStepEnabled;

  /// Masked, e.g. "t***@example.com".
  final String? recoveryEmail;
  final bool recoveryEmailVerified;

  /// Business verification request: pending | approved | rejected.
  final String? verificationStatus;

  /// A forgotten-PIN reset is waiting until this time.
  final DateTime? twoStepResetAt;
}

/// One row of Security activity (users/{uid}/securityEvents).
class SecurityEvent {
  const SecurityEvent({
    required this.id,
    required this.type,
    required this.title,
    required this.at,
    this.body,
    this.deviceId,
    this.deviceName,
    this.place,
    this.alert = false,
    this.resolved = false,
  });

  factory SecurityEvent.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return SecurityEvent(
      id: d.id,
      type: readString(m['type']) ?? 'info',
      title: readString(m['title']) ?? 'Security event',
      body: readString(m['body']),
      deviceId: readString(m['deviceId']),
      deviceName: readString(m['deviceName']),
      place: readString(m['place']),
      alert: m['alert'] == true,
      resolved: m['resolved'] == true,
      at: readTime(m['createdAt']) ?? DateTime.now(),
    );
  }

  final String id;
  final String type;
  final String title;
  final String? body;
  final String? deviceId;
  final String? deviceName;
  final String? place;

  /// Shows "Was this you?" until the owner secures the account.
  final bool alert;
  final bool resolved;
  final DateTime at;

  /// "New sign-in on iPhone 15 · Johannesburg".
  String get headline => place == null ? title : '$title · $place';
}

/// The newest alert that is still open, is recent and is about another device.
/// (This phone's own sign-in is not news to its owner.)
SecurityEvent? openAlert(List<SecurityEvent> events, {String? thisDeviceId, DateTime? now}) {
  final t = now ?? DateTime.now();
  for (final e in events) {
    if (!e.alert || e.resolved) continue;
    if (t.difference(e.at) > const Duration(days: 7)) continue;
    if (thisDeviceId != null && e.deviceId == thisDeviceId) continue;
    return e;
  }
  return null;
}

class AccountSecurityRepository {
  AccountSecurityRepository(this._db, this._auth, this._api);
  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final FunctionsApi _api;

  Stream<SecurityState> watchState(String uid) =>
      _db.doc('users/$uid/security/state').snapshots().map((s) => SecurityState.fromMap(s.data()));

  Stream<List<SecurityEvent>> watchEvents(String uid) => _db
      .collection('users/$uid/securityEvents')
      .orderBy('createdAt', descending: true)
      .limit(60)
      .snapshots()
      .map((s) => s.docs.map(SecurityEvent.fromDoc).toList());

  Future<void> setPin(String pin, {String? currentPin, String? recoveryEmail}) =>
      _api.setTwoStepPin(pin, currentPin: currentPin, recoveryEmail: recoveryEmail);
  Future<void> disablePin(String pin) => _api.disableTwoStepPin(pin);
  Future<void> setRecoveryEmail(String? email) => _api.setRecoveryEmail(email);
  Future<void> requestPinReset() => _api.requestPinReset();
  Future<void> cancelPinReset() => _api.cancelPinReset();

  /// Signs every other device out, then this one back in with a fresh token.
  Future<int> secureMyAccount({String keepDeviceId = ''}) async {
    final r = await _api.secureMyAccount(keepDeviceId: keepDeviceId);
    await _auth.signInWithCustomToken(r.customToken);
    return r.signedOut;
  }
}

final accountSecurityRepositoryProvider = Provider<AccountSecurityRepository>((ref) => AccountSecurityRepository(
      ref.watch(firestoreProvider),
      ref.watch(firebaseAuthProvider),
      ref.watch(functionsApiProvider),
    ));

final securityStateProvider = StreamProvider<SecurityState>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(const SecurityState());
  return ref.watch(accountSecurityRepositoryProvider).watchState(uid);
});

final securityEventsProvider = StreamProvider<List<SecurityEvent>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(const []);
  return ref.watch(accountSecurityRepositoryProvider).watchEvents(uid);
});

/// An unresolved "Was this you?" alert to show at the top of Settings and Chats.
final openSecurityAlertProvider = Provider<SecurityEvent?>((ref) {
  final events = ref.watch(securityEventsProvider).value ?? const [];
  return openAlert(events, thisDeviceId: ref.watch(thisDeviceProvider).value?.id);
});
