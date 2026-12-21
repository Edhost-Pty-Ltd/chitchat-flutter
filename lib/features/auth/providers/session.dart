import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/domain/user_profile.dart';

/// Where the user is in the sign-in lifecycle. The router redirects on this.
sealed class SessionState {
  const SessionState();
}

class SessionLoading extends SessionState {
  const SessionLoading();
}

class SignedOut extends SessionState {
  const SignedOut();
}

/// Phone verified, but this sign-in has not passed the login face check yet.
/// The server refuses everything else until it does (RN: faceLoginVerified=false).
class NeedsFace extends SessionState {
  const NeedsFace({required this.uid, required this.phone});
  final String uid;
  final String? phone;
}

/// Phone verified, but no users/{uid} profile yet (new account).
class NeedsProfile extends SessionState {
  const NeedsProfile({required this.uid, required this.phone});
  final String uid;
  final String? phone;
}

/// Signed in, but the profile could not be loaded (and nothing is cached).
class SessionError extends SessionState {
  const SessionError(this.error);
  final Object error;
}

class SignedIn extends SessionState {
  const SignedIn(this.profile);
  final UserProfile profile;
}

/// The signed-in user's own profile, live.
final myProfileProvider = StreamProvider<UserProfile?>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(null);
  return ref.watch(profileRepositoryProvider).watchProfile(uid);
});

final sessionProvider = Provider<SessionState>((ref) {
  final user = ref.watch(authUserProvider);
  if (user.isLoading && !user.hasValue) return const SessionLoading();
  final firebaseUser = user.value;
  // An anonymous session only exists while a new device waits to be linked.
  if (firebaseUser == null || firebaseUser.isAnonymous) {
    return const SignedOut();
  }

  // The face gate comes before the profile: rules refuse the profile read
  // until this sign-in is verified.
  final claims = ref.watch(sessionClaimsProvider);
  final c = claims.value;
  if (c == null || c.uid != firebaseUser.uid) {
    if (claims.hasError) return SessionError(claims.error!);
    return const SessionLoading();
  }
  // A reported account (faceRecheckProvider) goes back to the face check.
  if (!c.isCompanion && (!c.faceVerified || ref.watch(faceRecheckProvider))) {
    return NeedsFace(uid: firebaseUser.uid, phone: firebaseUser.phoneNumber);
  }

  final profile = ref.watch(myProfileProvider);
  // A cached profile wins over a later stream error, so a dropped connection
  // does not throw the user out of the app.
  // Riverpod keeps the previous value while reloading; after an account
  // switch that value belongs to the old uid and must be ignored.
  // A null carried over from the signed-out state would flash the profile
  // setup screen, so it counts as stale too.
  final stale =
      profile.isLoading &&
      (profile.value == null || profile.value!.uid != firebaseUser.uid);
  if (profile.hasValue && !stale) {
    final p = profile.value;
    return p != null
        ? SignedIn(p)
        : NeedsProfile(uid: firebaseUser.uid, phone: firebaseUser.phoneNumber);
  }
  if (profile.hasError) return SessionError(profile.error!);
  return const SessionLoading();
});

/// The signed-in profile, for screens under signed-in routes.
///
/// When the session ends (sign-out, or the profile stream fails) those screens
/// can rebuild once more before the router replaces them, so this returns an
/// empty profile instead of throwing.
final meProvider = Provider<UserProfile>((ref) {
  final s = ref.watch(sessionProvider);
  if (s is SignedIn) return s.profile;
  return UserProfile(uid: ref.watch(currentUidProvider) ?? '');
});
