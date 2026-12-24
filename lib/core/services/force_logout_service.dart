import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/routing/routes.dart';
import '../../features/auth/data/auth_repository.dart';

/// Enforces single-login per phone number across both app flavors.
/// When a user logs into the other app with the same number, this service
/// detects it and forces logout with a dialog explaining why.
final forceLogoutServiceProvider = Provider((ref) {
  return ForceLogoutService(
    firestore: FirebaseFirestore.instance,
    auth: ref.watch(authRepositoryProvider),
    ref: ref,
  );
});

class ForceLogoutService {
  final FirebaseFirestore _firestore;
  final AuthRepository _auth;
  final Ref _ref;
  StreamSubscription<DocumentSnapshot>? _subscription;
  bool _isLoggingOut = false;

  ForceLogoutService({
    required FirebaseFirestore firestore,
    required AuthRepository auth,
    required Ref ref,
  }) : _firestore = firestore,
       _auth = auth,
       _ref = ref;

  /// Start listening for force logout events on this device
  void startListening(String uid, String deviceId) {
    _subscription?.cancel();
    _subscription = _firestore
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(deviceId)
        .snapshots()
        .listen((snapshot) {
          if (!snapshot.exists) return;

          final data = snapshot.data();
          if (data == null) return;

          // Check if force logout flag is set
          if (data['forceLogout'] == true && !_isLoggingOut) {
            final reason = data['logoutReason'] as String? ?? 'another device';
            final otherApp = data['loggedInOn'] as String? ?? 'the other app';
            _handleForceLogout(reason, otherApp);
          }
        });
  }

  /// Stop listening when user logs out normally
  void stopListening() {
    _subscription?.cancel();
    _subscription = null;
  }

  /// Handle force logout event - logout immediately without asking
  Future<void> _handleForceLogout(String reason, String otherApp) async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;

    try {
      // Get the router from provider
      final routerInstance = _ref.read(goRouterProvider);
      final context = routerInstance.routerDelegate.navigatorKey.currentContext;

      // Force logout immediately
      await _auth.signOut();

      // Show non-blocking notification after logout
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'You were logged out because you signed in on $otherApp',
            ),
            duration: const Duration(seconds: 6),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'Dismiss',
              onPressed: () {
                ScaffoldMessenger.of(context).hideCurrentSnackBar();
              },
            ),
          ),
        );
      }

      // Navigate to login screen
      routerInstance.go('/login');
    } finally {
      _isLoggingOut = false;
    }
  }

  void dispose() {
    stopListening();
  }
}
