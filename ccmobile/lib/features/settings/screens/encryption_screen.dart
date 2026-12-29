import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/state_views.dart';
import '../../security/widgets/security_widgets.dart';

/// Settings > Privacy centre > Encryption.
///
/// This page must stay true to what the app and servers do today. If
/// end-to-end encryption ships, change it here and in the call screen banner.
class EncryptionScreen extends StatelessWidget {
  const EncryptionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const green = Color(0xFF22C55E);
    const amber = Color(0xFFF59E0B);
    return Scaffold(
      appBar: AppBar(title: const Text('Encryption')),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(top: Gap.sm, bottom: Gap.xxl),
          children: [
            SoftCard(
              tint: amber,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, color: amber),
                  Gap.w12,
                  Expanded(
                    child: Text(
                      'ChitChat does not use end-to-end encryption yet. Your messages and calls are encrypted on their way to our servers, '
                      'and our servers can read them while they are stored. End-to-end encryption is planned.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
            const SectionHeader('How your data is protected today'),
            const _Fact(
              icon: Icons.lock_outline,
              color: green,
              title: 'Encrypted in transit',
              body: 'Messages, photos, voice notes and calls travel between your phone and our servers over TLS, the same encryption your bank uses. '
                  'People on the same Wi-Fi or mobile network cannot read them.',
            ),
            const _Fact(
              icon: Icons.storage_outlined,
              color: green,
              title: 'Encrypted at rest by Google Cloud',
              body: 'Messages (Firestore) and media (Cloud Storage) are encrypted on disk by Google Cloud. '
                  'This protects against stolen disks. It does not stop our own systems from reading the data, because we hold the keys.',
            ),
            const _Fact(
              icon: Icons.timer_outlined,
              color: green,
              title: 'Deleted from servers after 72 hours',
              body: 'ChitChat removes messages from its servers 72 hours after they are sent, or sooner when a chat has a disappearing timer. '
                  'Copies you keep on your phone, starred messages and chats you saved stay on your side.',
            ),
            const _Fact(
              icon: Icons.call_outlined,
              color: green,
              title: 'Calls: encrypted in transit, not end-to-end',
              body: 'Voice and video calls go through our LiveKit media server using WebRTC (DTLS-SRTP). '
                  'The audio and video are encrypted between your phone and that server. The server decodes them to pass them on, so calls are not end-to-end encrypted.',
            ),
            const SectionHeader('What this means'),
            const _Fact(
              icon: Icons.visibility_outlined,
              color: amber,
              title: 'Who could read stored messages',
              body: 'ChitChat staff with access to the database could technically read stored messages during the 72 hour window. '
                  'Access is limited to people who run the service, and we do not read messages for any other purpose. '
                  'Other users, advertisers and people on the network cannot.',
            ),
            const _Fact(
              icon: Icons.phone_iphone,
              color: amber,
              title: 'On your phone',
              body: 'Messages kept on your phone are stored in the app\'s private storage. ChitChat does not add its own encryption on top, '
                  'so a screen lock on your phone is what protects them. Use a PIN or Face ID app lock for more.',
            ),
            const _Fact(
              icon: Icons.upcoming_outlined,
              color: amber,
              title: 'Planned: end-to-end encryption',
              body: 'End-to-end encryption would keep keys on your devices so that nobody, including us, could read your messages. It is planned, and this page will change when it is available.',
            ),
            const _Fact(
              icon: Icons.verified_user_outlined,
              color: green,
              title: 'Protecting your account',
              body: 'A face check and a text message code protect every new sign-in. Two-step verification adds a PIN. '
                  'Turn them on in Privacy centre > Sign-in and devices.',
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.color, required this.title, required this.body});
  final IconData icon;
  final Color color;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SoftCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, size: 21, color: color),
          ),
          Gap.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Gap.h4,
                Text(body, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
