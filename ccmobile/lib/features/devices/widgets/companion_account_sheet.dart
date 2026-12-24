import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/device/device_identity.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/avatar.dart';
import '../../auth/providers/session.dart';
import '../../auth/providers/session_actions.dart';
import '../data/linked_devices_repository.dart';

/// "You" on web and desktop. A linked computer has no settings of its own:
/// the profile, privacy and the rest are managed on the phone. This shows
/// who is signed in and lets the user log this computer out (which also
/// removes it from the phone's Linked devices).
Future<void> showCompanionAccount(BuildContext context) => showAppSheet<void>(
      context: context,
      builder: (_) => const _CompanionAccount(),
    );

class _CompanionAccount extends ConsumerStatefulWidget {
  const _CompanionAccount();

  @override
  ConsumerState<_CompanionAccount> createState() => _CompanionAccountState();
}

class _CompanionAccountState extends ConsumerState<_CompanionAccount> {
  bool _busy = false;

  Future<void> _logOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('This computer will be unlinked from your phone. Scan the QR code again to use it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Log out')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    try {
      // Off the phone's Linked devices list first, while still signed in.
      final id = await stableDeviceId(ref.read(sharedPrefsProvider));
      await ref.read(linkedDevicesRepositoryProvider).remove(id).timeout(const Duration(seconds: 10));
    } catch (_) {
      // Offline or already removed: the phone can still remove it later.
    }
    nav.pop();
    await ref.read(sessionActionsProvider).signOutRemovedCompanion();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final brand = ref.watch(brandProvider);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Avatar(name: me.bestName, photoPath: me.photoPath, size: 84),
          const SizedBox(height: 14),
          Text(me.bestName, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          if (me.phoneNumber != null) ...[
            const SizedBox(height: 4),
            Text(prettyPhone(me.phoneNumber!), style: TextStyle(color: muted)),
          ],
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.phone_iphone_rounded, color: muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'This computer is linked to your phone. Your profile, privacy and other settings are managed in ${brand.appName} on your phone.',
                    style: TextStyle(color: muted, fontSize: 13, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _logOut,
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
                side: BorderSide(color: theme.colorScheme.error.withValues(alpha: 0.5)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Log out'),
            ),
          ),
        ],
      ),
    );
  }
}
