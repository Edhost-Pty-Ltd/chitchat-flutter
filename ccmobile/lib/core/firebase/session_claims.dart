import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/local_db.dart';
import 'firebase_providers.dart';

/// What the ID token says about this sign-in. Same checks as the server
/// (functions/src/auth/session_gate.ts, firestore.rules sessionOk()).
class SessionClaims {
  const SessionClaims({
    required this.uid,
    required this.isCompanion,
    required this.deviceId,
    required this.faceVerified,
    this.app,
  });

  final String uid;

  /// Linked companion device acting as the owner (RN: isCompanion).
  final bool isCompanion;

  /// The companion's device id (claim `deviceId`), null on a primary phone.
  final String? deviceId;

  /// This sign-in passed the login face check (or needs none).
  final bool faceVerified;

  /// Which app this sign-in is for (`business` / `messenger`). On the web this
  /// is the app of the phone that linked it (functions getDeviceLink).
  final String? app;

  static SessionClaims fromClaims(String uid, Map<String, dynamic> claims) {
    final authTime = claims['auth_time'];
    final sessions = claims['faceSessions'];
    final verified =
        claims['faceOk'] == true ||
        (sessions is List &&
            authTime is num &&
            sessions.any((t) => t is num && t.toInt() == authTime.toInt()));
    return SessionClaims(
      uid: uid,
      isCompanion: claims['companion'] == true,
      deviceId: claims['deviceId'] as String?,
      faceVerified: verified,
      app: claims['app'] as String?,
    );
  }
}

/// Claims of the current ID token. Re-evaluates whenever the token changes
/// (authUserProvider listens to idTokenChanges, so getIdToken(true) after the
/// face check refreshes this).
final sessionClaimsProvider = FutureProvider<SessionClaims?>((ref) async {
  final user = ref.watch(authUserProvider).value;
  if (user == null || user.isAnonymous) return null;
  final local = ref.watch(localDbProvider);
  final key = 'claims:${user.uid}';
  try {
    final token = await user.getIdTokenResult();
    final claims = token.claims ?? const <String, dynamic>{};
    local.kvSet(key, jsonEncode(jsonSafe(claims)));
    return SessionClaims.fromClaims(user.uid, claims);
  } catch (e) {
    // Offline with an expired token: the refresh fails. Use the claims this
    // sign-in last had, so the cached chats still open; Firestore and the
    // functions recheck the real token once the network is back.
    final cached = local.kvGet(key);
    if (cached == null) rethrow;
    return SessionClaims.fromClaims(
      user.uid,
      Map<String, dynamic>.from(jsonDecode(cached.value) as Map),
    );
  }
});

/// True on a linked companion device. Owner-only screens and actions check this.
final isCompanionProvider = Provider<bool>(
  (ref) => ref.watch(sessionClaimsProvider).value?.isCompanion ?? false,
);
