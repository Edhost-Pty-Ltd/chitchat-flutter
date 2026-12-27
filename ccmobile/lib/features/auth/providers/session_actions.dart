import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/local_db.dart';
import '../../chats/data/presence_service.dart';
import '../../devices/data/linked_devices_repository.dart';
import '../../notifications/services/push_service.dart';
import '../data/auth_repository.dart';

/// Sign-out in the right order: while still authenticated, remove this
/// device's push row and mark presence offline; then sign out of Firebase.
/// The router sends the user to sign-in when the auth state changes.
class SessionActions {
  SessionActions(this._ref);
  final Ref _ref;

  Future<void> signOut() async {
    final uid = _ref.read(currentUidProvider);
    if (uid != null) {
      await _ref.read(pushServiceProvider).unregister(uid);
    }
    _ref.read(presenceServiceProvider).stop();
    await _ref.read(linkedDevicesRepositoryProvider).clearLocalLink();
    _clearDeviceCache();
    await _ref.read(authRepositoryProvider).signOut();
  }

  /// Chats, messages and media links kept on this phone go with the account.
  void _clearDeviceCache() {
    final uid = _ref.read(authUserProvider).value?.uid;
    final local = _ref.read(localDbProvider);
    if (uid != null) {
      local.clearOwner(uid);
      local.kvRemove('claims:$uid');
      // Chats kept on this phone (ChatArchive) go too, with the setting:
      // signing in again starts without them.
      local.kvRemove('keepChats:$uid');
      local.kvRemove('keepSyncedAt:$uid');
      local.kvClear('keepSince:$uid:');
    }
    local.kvClear('url:');
  }

  /// The owner removed this companion (RN signOutRemovedCompanion). Its
  /// session no longer has access, so only local cleanup is attempted.
  Future<void> signOutRemovedCompanion() async {
    _ref.read(presenceServiceProvider).stop();
    await _ref.read(linkedDevicesRepositoryProvider).clearLocalLink();
    _clearDeviceCache();
    await _ref.read(authRepositoryProvider).signOut();
  }
}

final sessionActionsProvider = Provider<SessionActions>(SessionActions.new);
