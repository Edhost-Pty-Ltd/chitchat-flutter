import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/brand_config.dart';
import '../../core/firebase/firebase_providers.dart';
import '../../core/routing/routes.dart';
import '../../features/auth/providers/session_actions.dart';
import '../../features/notifications/services/push_service.dart';

/// One account, one app: a phone number is signed in to ChitChat Messenger
/// or ChitChat Business, never both at once.
///
/// The server records the app of every sign-in as users/{uid}.activeApp
/// (verifyOtp, completeRegistration). This watches it: when the account signs
/// in to the other app, this app signs out at once and says why. It also
/// honours forceLogout on this phone's device row (enforceSingleLogin: the
/// same app signed in on another phone).
final forceLogoutServiceProvider = Provider((ref) {
  final s = ForceLogoutService(ref);
  ref.onDispose(s.stopListening);
  return s;
});

class ForceLogoutService {
  ForceLogoutService(this._ref);
  final Ref _ref;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _deviceSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userSub;
  bool _isLoggingOut = false;

  static String appName(String key) =>
      key == 'business' ? 'ChitChat Business' : 'ChitChat Messenger';

  /// Start watching after sign-in (not on companions: they follow the phone).
  void startListening(String uid, String deviceId) {
    stopListening();
    final db = _ref.read(firestoreProvider);
    final myApp = _ref.read(brandProvider).appKey;

    _userSub = db.collection('users').doc(uid).snapshots().listen(
      (snap) {
        // Only the server's copy counts. The offline cache can still hold
        // the document from before this sign-in (activeApp = the other app)
        // and would sign out the session that just took over.
        if (snap.metadata.isFromCache) return;
        final active = snap.data()?['activeApp'];
        if (active is String && active.isNotEmpty && active != myApp) {
          _forceLogout(
            'Signed in on ${appName(active)}',
            'Your number was used to sign in to ${appName(active)}. '
                'One account can use one ChitChat app at a time, so you were signed out of ${appName(myApp)}.',
          );
        }
      },
      onError: (Object e) =>
          debugPrint('[forceLogout] account listener stopped: $e'),
    );

    _deviceSub = db
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(deviceId)
        .snapshots()
        .listen(
          (snap) {
            if (snap.metadata.isFromCache) return;
            final data = snap.data();
            if (data == null || data['forceLogout'] != true) return;
            // A flag from before this sign-in is left over from the last
            // time this app was signed out here (the app was closed, so it
            // could not clear its row). This sign-in is the newest; clear it.
            if (_staleFlag(data)) {
              unawaited(snap.reference.update({
                'forceLogout': FieldValue.delete(),
                'logoutReason': FieldValue.delete(),
                'loggedInOn': FieldValue.delete(),
                'loggedOutAt': FieldValue.delete(),
              }).then((_) {
                // The row could not be written while it was flagged; save
                // this sign-in's push tokens now.
                return _ref.read(pushServiceProvider).registerDevice(uid);
              }).catchError((Object e) => debugPrint('[forceLogout] clear failed: $e')));
              return;
            }
            final where = data['loggedInOn'] as String? ?? 'another phone';
            _forceLogout(
              'Signed in on another phone',
              'Your number was used to sign in on $where, so you were signed out here.',
            );
          },
          onError: (Object e) =>
              debugPrint('[forceLogout] device listener stopped: $e'),
        );
  }

  /// Whether the device's forceLogout was set before this sign-in.
  bool _staleFlag(Map<String, dynamic> data) {
    final at = data['loggedOutAt'];
    final signedIn = _ref.read(firebaseAuthProvider).currentUser?.metadata.lastSignInTime;
    if (at is! Timestamp || signedIn == null) return false;
    return at.toDate().isBefore(signedIn.subtract(const Duration(seconds: 2)));
  }

  void stopListening() {
    _userSub?.cancel();
    _deviceSub?.cancel();
    _userSub = null;
    _deviceSub = null;
  }

  Future<void> _forceLogout(String title, String message) async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    stopListening();
    try {
      // Full sign-out: this device's push row, presence, local cache.
      await _ref.read(sessionActionsProvider).signOut();
    } catch (e) {
      debugPrint('[forceLogout] sign-out failed: $e');
    } finally {
      _isLoggingOut = false;
    }
    // The router shows the sign-in screen once the session ends; explain why.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final context = _ref
        .read(goRouterProvider)
        .routerDelegate
        .navigatorKey
        .currentContext;
    if (context == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.phonelink_lock_rounded, size: 32),
        title: Text(title),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}
