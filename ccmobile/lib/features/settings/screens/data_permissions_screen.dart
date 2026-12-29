import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/state_views.dart';
import '../../security/widgets/security_widgets.dart';
import '../data/data_export.dart';

/// One phone permission the app may ask for, and why.
class PermissionInfo {
  const PermissionInfo(this.id, this.title, this.why, this.icon, this.permission);
  final String id;
  final String title;
  final String why;
  final IconData icon;
  final Permission? permission;
}

const kPermissionInfos = <PermissionInfo>[
  PermissionInfo('camera', 'Camera', 'Take photos and videos, video calls, scan QR codes to link a device, and the face check when you sign in.', Icons.photo_camera_outlined, Permission.camera),
  PermissionInfo('mic', 'Microphone', 'Voice notes, voice and video calls, and video recording.', Icons.mic_none, Permission.microphone),
  PermissionInfo('photos', 'Photos and videos', 'Pick pictures and videos to send, and save media you receive.', Icons.photo_library_outlined, Permission.photos),
  PermissionInfo('contacts', 'Contacts', 'Find which of your contacts are on ChitChat. Only phone numbers are sent to match them, never names.', Icons.contacts_outlined, Permission.contacts),
  PermissionInfo('location', 'Location', 'Share your location in a chat, only when you choose to.', Icons.location_on_outlined, Permission.locationWhenInUse),
  PermissionInfo('notifications', 'Notifications', 'Alert you to new messages, calls and security alerts.', Icons.notifications_none, Permission.notification),
  PermissionInfo('faceid', 'Face ID / fingerprint', 'Unlock the app when you turn on App lock. Your fingerprint or face never leaves your phone.', Icons.face_retouching_natural, null),
];

/// Short label for a permission status.
String permissionLabel(PermissionStatus s) => switch (s) {
      PermissionStatus.granted => 'Allowed',
      PermissionStatus.limited => 'Limited',
      PermissionStatus.provisional => 'Allowed quietly',
      PermissionStatus.permanentlyDenied => 'Blocked in Settings',
      PermissionStatus.restricted => 'Restricted',
      PermissionStatus.denied => 'Not allowed yet',
    };

/// What each permission currently allows, read fresh every time the screen opens or resumes.
final permissionStatusesProvider = FutureProvider.autoDispose<Map<String, String>>((ref) async {
  final out = <String, String>{};
  for (final info in kPermissionInfos) {
    try {
      if (info.permission != null) {
        out[info.id] = permissionLabel(await info.permission!.status);
      } else {
        final auth = LocalAuthentication();
        final ok = await auth.isDeviceSupported() && await auth.canCheckBiometrics;
        out[info.id] = ok ? 'Available' : 'Not available';
      }
    } catch (_) {
      out[info.id] = 'Managed by your device';
    }
  }
  return out;
});

/// Settings > Privacy centre > Data and permissions.
class DataPermissionsScreen extends ConsumerStatefulWidget {
  const DataPermissionsScreen({super.key});

  @override
  ConsumerState<DataPermissionsScreen> createState() => _DataPermissionsScreenState();
}

class _DataPermissionsScreenState extends ConsumerState<DataPermissionsScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from system Settings: show what the person just changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(permissionStatusesProvider);
  }

  bool get _desktop => kIsWeb || PlatformInfo.isDesktop;

  Future<void> _export() async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    final file = await runWithProgress(context, () => ref.read(dataExporterProvider).export(uid), label: 'Preparing your data…');
    if (file == null || !mounted) return;
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: 'My ChitChat data'));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statuses = ref.watch(permissionStatusesProvider).value ?? const <String, String>{};
    return Scaffold(
      appBar: AppBar(title: const Text('Data and permissions')),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(top: Gap.sm, bottom: Gap.xxl),
          children: [
            const SectionHeader('What ChitChat stores'),
            const _Store(Icons.person_outline, 'Your profile', 'Name, photo, about and phone number. Kept until you delete your account.'),
            const _Store(Icons.chat_bubble_outline, 'Messages and media', 'Kept on our servers for up to 72 hours (or your chat\'s disappearing timer), then deleted. Copies you save or star stay with you.'),
            const _Store(Icons.contacts_outlined, 'Contact matching', 'Your phone sends phone numbers, not names, to find who is on ChitChat. We remember which ChitChat accounts are in your phone book so "Who can message me" can work.'),
            const _Store(Icons.call_outlined, 'Call history', 'Who you called, when, and for how long. You can delete entries in Calls.'),
            const _Store(Icons.devices_other_outlined, 'Devices and sign-ins', 'The phones and linked devices on your account, and a log of new sign-ins (Security activity).'),
            const _Store(Icons.face_retouching_natural, 'Face check', 'A face reference used only to confirm it is you when you sign in, held by our face verification service.'),
            const _Store(Icons.donut_large_outlined, 'Status updates', 'Shown to the people you choose until they expire, then archived for you.'),
            SectionHeader('Phone permissions', trailing: TextButton(onPressed: _desktop ? null : openAppSettings, child: const Text('Open settings'))),
            if (_desktop)
              SoftCard(child: Text('Your computer asks for these when they are needed. Change them in your system settings.', style: theme.textTheme.bodyMedium)),
            SettingsGroup(children: [
              for (final info in kPermissionInfos)
                ListTile(
                  leading: Icon(info.icon, color: theme.colorScheme.primary),
                  title: Text(info.title),
                  subtitle: Text(info.why),
                  trailing: Text(
                    statuses[info.id] ?? '…',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: statuses[info.id] == 'Allowed' || statuses[info.id] == 'Available' ? const Color(0xFF16A34A) : theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  isThreeLine: true,
                  onTap: _desktop ? null : openAppSettings,
                ),
            ]),
            const SectionHeader('Your data'),
            SettingsGroup(children: [
              SettingsRow(icon: Icons.download_outlined, title: 'Request my data', subtitle: 'Get a JSON copy of your profile, settings, devices and call history', onTap: _export),
              SettingsRow(icon: Icons.history, title: 'Security activity', onTap: () => context.push(Routes.securityActivity)),
              SettingsRow(
                icon: Icons.delete_outline,
                color: theme.colorScheme.error,
                title: 'Delete my account',
                subtitle: 'Permanently remove your account and data',
                onTap: () => context.push(Routes.account),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _Store extends StatelessWidget {
  const _Store(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SoftCard(
      padding: const EdgeInsets.all(Gap.md),
      margin: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: theme.colorScheme.primary),
          Gap.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Gap.h4,
                Text(body, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
