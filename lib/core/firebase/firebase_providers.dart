import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/brand_config.dart';
import '../storage/local_db.dart';
import 'session_claims.dart';

export 'session_claims.dart';

/// Firebase SDK singletons as providers, so tests can override them.
/// The Firebase app for data (auth, Firestore, Storage, RTDB, Functions).
/// The default app normally; a demo-chitchat app when running against the
/// emulators (bootstrap overrides this). Messaging always uses the default
/// app because FCM has no emulator.
final firebaseAppProvider = Provider<FirebaseApp>((ref) => Firebase.app());

final firebaseAuthProvider = Provider<FirebaseAuth>(
  (ref) => FirebaseAuth.instanceFor(app: ref.watch(firebaseAppProvider)),
);

/// The app's Firestore database: `chitchat-za` in africa-south1 (Johannesburg),
/// next to the functions. The project's `(default)` database is in the US and
/// still serves the React Native app. Must match functions FIRESTORE_DATABASE_ID.
const kFirestoreDatabaseId = 'chitchat-za';
final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instanceFor(
    app: ref.watch(firebaseAppProvider),
    databaseId: kFirestoreDatabaseId,
  ),
);
final storageProvider = Provider<FirebaseStorage>(
  // Default retries run for 10 minutes on a failing upload, which looks
  // like "Uploading..." forever; fail within a minute instead.
  (ref) => FirebaseStorage.instanceFor(app: ref.watch(firebaseAppProvider))
    ..setMaxUploadRetryTime(const Duration(seconds: 60))
    ..setMaxOperationRetryTime(const Duration(seconds: 30)),
);

/// Presence and typing (europe-west1; the Realtime Database has no African
/// location). The flavor config files carry no database URL, so it is set here.
/// The emulator app brings its own URL (bootstrap).
const kRealtimeDbUrl =
    'https://chitchatbusiness-880ce-default-rtdb.europe-west1.firebasedatabase.app';
final realtimeDbProvider = Provider<FirebaseDatabase>((ref) {
  final app = ref.watch(firebaseAppProvider);
  return FirebaseDatabase.instanceFor(
    app: app,
    databaseURL: app.name == defaultFirebaseAppName ? kRealtimeDbUrl : null,
  );
});
final messagingProvider = Provider<FirebaseMessaging>(
  (ref) => FirebaseMessaging.instance,
);
final functionsProvider = Provider<FirebaseFunctions>(
  (ref) => FirebaseFunctions.instanceFor(
    app: ref.watch(firebaseAppProvider),
    region: ref.watch(brandProvider).functionsRegion,
  ),
);

/// The signed-in Firebase user (null when signed out).
final authUserProvider = StreamProvider<User?>(
  (ref) => ref.watch(firebaseAuthProvider).idTokenChanges(),
);

/// Current uid once the session is unlocked, else null. Most data providers
/// depend on this, so nothing reads Firestore before the login face check
/// (rules would refuse it) or during an anonymous device-link session.
final currentUidProvider = Provider<String?>((ref) {
  final user = ref.watch(authUserProvider).value;
  if (user == null || user.isAnonymous) return null;
  final claims = ref.watch(sessionClaimsProvider).value;
  if (claims == null || claims.uid != user.uid) return null;
  if (!claims.isCompanion && ref.watch(faceRecheckProvider)) return null;
  return claims.isCompanion || claims.faceVerified ? user.uid : null;
});

/// This account was reported (functions onReportCreated): the owner has to
/// pass the face check again before the app shows anything. The server also
/// drops the account's verified sign-ins, so Firestore and the functions
/// refuse it until then; this flag makes the app react at once instead of
/// when its token next refreshes.
final _faceRecheckDocProvider = StreamProvider<bool>((ref) {
  final user = ref.watch(authUserProvider).value;
  if (user == null || user.isAnonymous) return Stream.value(false);
  final local = ref.watch(localDbProvider);
  final key = 'faceRecheck:${user.uid}';
  return ref
      .watch(firestoreProvider)
      .doc('users/${user.uid}/private/face')
      .snapshots()
      .map((d) {
        final required = d.data()?['recheckRequired'] == true;
        local.kvSet(key, required ? '1' : '0');
        if (required) {
          // Pick up the server's removal of this sign-in's face session, once
          // per request (the refresh rebuilds this provider).
          final at = d.data()?['recheckAt'];
          final id = '${user.uid}:${at is Timestamp ? at.millisecondsSinceEpoch : ''}';
          if (_refreshedFor.add(id)) user.getIdToken(true).ignore();
        }
        return required;
      });
});
final _refreshedFor = <String>{};

/// Whether a face recheck is pending. Once the server removed the session,
/// the flag can no longer be read (rules refuse), and the token claims keep
/// the user on the face screen instead.
final faceRecheckProvider = Provider<bool>((ref) {
  final v = ref.watch(_faceRecheckDocProvider);
  return v.hasValue && !v.hasError && v.value!;
});

/// The face check is shown because this account was reported (for the
/// screen's wording). Kept on the device: after the token refresh the flag
/// itself is unreadable.
bool faceRecheckNotice(LocalDb local, String uid) =>
    local.kvGet('faceRecheck:$uid')?.value == '1';

/// Current uid, for code that only runs while signed in.
String requireUid(Ref ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) throw StateError('Not signed in');
  return uid;
}
