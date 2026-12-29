import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/state_views.dart';
import '../data/account_security.dart';
import '../widgets/security_widgets.dart';

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// True for something that looks like an email address.
bool looksLikeEmail(String v) => v.length <= 200 && _emailPattern.hasMatch(v.trim());

/// Settings > Account > Account recovery: the ways back into the account, and a recovery email.
class AccountRecoveryScreen extends ConsumerWidget {
  const AccountRecoveryScreen({super.key});

  Future<void> _editEmail(BuildContext context, WidgetRef ref) async {
    final email = await promptText(context, title: 'Recovery email', hint: 'name@example.com', maxLength: 200, confirmLabel: 'Save');
    if (email == null || !context.mounted) return;
    if (!looksLikeEmail(email)) {
      showSnack(context, 'Enter a valid email address.', error: true);
      return;
    }
    await runWithProgress(context, () => ref.read(accountSecurityRepositoryProvider).setRecoveryEmail(email.trim().toLowerCase()), label: 'Saving…');
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(context, title: 'Remove recovery email?', message: 'We will no longer keep this address for your account.', confirmLabel: 'Remove', destructive: true);
    if (!ok || !context.mounted) return;
    await runWithProgress(context, () => ref.read(accountSecurityRepositoryProvider).setRecoveryEmail(null), label: 'Removing…');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(securityStateProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Account recovery')),
      body: AsyncValueView(
        value: state,
        onRetry: () => ref.invalidate(securityStateProvider),
        data: (s) => ReadableWidth(
          child: ListView(
            padding: const EdgeInsets.only(top: Gap.md, bottom: Gap.xxl),
            children: [
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ways back into your account', style: theme.textTheme.titleMedium),
                    Gap.h12,
                    _Option(icon: Icons.sms_outlined, title: 'Your phone number', body: 'A text message code to your number signs you in on a new phone.'),
                    _Option(icon: Icons.face_retouching_natural, title: 'Face check', body: 'A face check on every new sign-in confirms it is you.'),
                    _Option(
                      icon: Icons.pin_outlined,
                      title: 'Two-step PIN',
                      body: s.twoStepEnabled ? 'On. You need the PIN on every new phone.' : 'Off. Turn it on for a second lock.',
                    ),
                  ],
                ),
              ),
              SettingsGroup(children: [
                SettingsRow(
                  icon: Icons.pin_outlined,
                  title: 'Two-step verification',
                  subtitle: s.twoStepEnabled ? 'On' : 'Off',
                  onTap: () => context.push(Routes.twoStep),
                ),
                SettingsRow(
                  icon: Icons.alternate_email,
                  title: 'Recovery email',
                  subtitle: s.recoveryEmail == null ? 'Add an email' : '${s.recoveryEmail}${s.recoveryEmailVerified ? '' : '  ·  not verified'}',
                  onTap: () => _editEmail(context, ref),
                ),
                if (s.recoveryEmail != null)
                  SettingsRow(icon: Icons.delete_outline, title: 'Remove recovery email', color: theme.colorScheme.error, onTap: () => _remove(context, ref)),
                SettingsRow(icon: Icons.history, title: 'Security activity', onTap: () => context.push(Routes.securityActivity)),
              ]),
              if (s.recoveryEmail != null && !s.recoveryEmailVerified)
                SoftCard(
                  tint: const Color(0xFFF59E0B),
                  child: Text(
                    'Your email is saved but not verified yet. ChitChat cannot send email codes at the moment, '
                    'so it is not used to sign you in or reset anything.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
                child: Text(
                  'If you lose your phone, sign in on a new one with your number. Your old phone stops working there. '
                  'If you forget your PIN, ask for a reset on a phone that is already signed in. The PIN is cleared after 7 days.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: theme.colorScheme.primary),
          Gap.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                Text(body, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
