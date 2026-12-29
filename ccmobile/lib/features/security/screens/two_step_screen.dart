import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/state_views.dart';
import '../data/account_security.dart';
import '../widgets/security_widgets.dart';

/// Settings > Account > Two-step verification (6-digit PIN).
///
/// The PIN is checked on the server (salted hash, lockout after 5 wrong tries)
/// whenever this number is registered on a new phone, right after the text
/// message code. This phone and other signed-in phones are not asked.
class TwoStepScreen extends ConsumerWidget {
  const TwoStepScreen({super.key});

  Future<void> _turnOn(BuildContext context, WidgetRef ref) async {
    final first = await askPin(context, title: 'Create a 6-digit PIN', subtitle: 'You will need it whenever this number is registered on a new phone.');
    if (first == null || !context.mounted) return;
    final again = await askPin(
      context,
      title: 'Confirm your PIN',
      subtitle: 'Enter the same 6 digits again.',
      onSubmit: (pin) async => pin == first ? null : 'The PINs do not match. Try again.',
    );
    if (again == null || !context.mounted) return;
    final done = await runWithProgress<bool>(context, () async {
      await ref.read(accountSecurityRepositoryProvider).setPin(first);
      return true;
    }, label: 'Turning on…');
    if (done == true && context.mounted) {
      showSnack(context, 'Two-step verification is on.');
      if (ref.read(securityStateProvider).value?.recoveryEmail == null) context.push(Routes.recovery);
    }
  }

  Future<void> _change(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(accountSecurityRepositoryProvider);
    String? current;
    String? next;
    // Ask for the current PIN first; the server checks it with the new one.
    current = await askPin(context, title: 'Enter your current PIN', subtitle: 'To change it, enter the PIN you use now.');
    if (current == null || !context.mounted) return;
    next = await askPin(context, title: 'Choose a new PIN', subtitle: '6 digits.');
    if (next == null || !context.mounted) return;
    final newPin = next;
    final confirmed = await askPin(
      context,
      title: 'Confirm the new PIN',
      subtitle: 'Enter the new 6 digits again.',
      onSubmit: (pin) async {
        if (pin != newPin) return 'The PINs do not match. Try again.';
        try {
          await repo.setPin(newPin, currentPin: current);
          return null;
        } catch (e) {
          return AppException.from(e).message;
        }
      },
    );
    if (confirmed != null && context.mounted) showSnack(context, 'PIN changed.');
  }

  Future<void> _turnOff(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(accountSecurityRepositoryProvider);
    final pin = await askPin(
      context,
      title: 'Turn off two-step verification',
      subtitle: 'Enter your PIN to confirm.',
      onSubmit: (pin) async {
        try {
          await repo.disablePin(pin);
          return null;
        } catch (e) {
          return AppException.from(e).message;
        }
      },
    );
    if (pin != null && context.mounted) showSnack(context, 'Two-step verification is off.');
  }

  Future<void> _forgot(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Forgot your PIN?',
      message: 'Your PIN is cleared after 7 days. Until then, new phones still need it. '
          'You get a security alert, and you can cancel any time.',
      confirmLabel: 'Start the 7 day wait',
    );
    if (!ok || !context.mounted) return;
    await runWithProgress(context, () => ref.read(accountSecurityRepositoryProvider).requestPinReset(), label: 'Saving…');
  }

  Future<void> _cancelReset(BuildContext context, WidgetRef ref) async {
    await runWithProgress(context, () => ref.read(accountSecurityRepositoryProvider).cancelPinReset(), label: 'Cancelling…');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(securityStateProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Two-step verification')),
      body: AsyncValueView(
        value: state,
        onRetry: () => ref.invalidate(securityStateProvider),
        data: (s) => ReadableWidth(
          child: ListView(
            padding: const EdgeInsets.only(top: Gap.md, bottom: Gap.xxl),
            children: [
              SoftCard(
                tint: s.twoStepEnabled ? const Color(0xFF22C55E) : theme.colorScheme.primary,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(s.twoStepEnabled ? Icons.verified_user_outlined : Icons.pin_outlined, size: 32, color: s.twoStepEnabled ? const Color(0xFF22C55E) : theme.colorScheme.primary),
                    Gap.w16,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.twoStepEnabled ? 'Two-step verification is on' : 'Add a second lock to your number', style: theme.textTheme.titleMedium),
                          Gap.h8,
                          Text(
                            s.twoStepEnabled
                                ? 'When someone registers your number on a new phone, they need the text message code and your PIN. Five wrong PINs in a row lock the PIN for a while.'
                                : 'Set a 6-digit PIN. It is asked after the text message code whenever your number is registered on a new phone, so a stolen code alone is not enough.',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!s.twoStepEnabled)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
                  child: FilledButton(onPressed: () => _turnOn(context, ref), child: const Text('Turn on')),
                )
              else
                SettingsGroup(children: [
                  SettingsRow(icon: Icons.password_outlined, title: 'Change PIN', onTap: () => _change(context, ref)),
                  SettingsRow(
                    icon: Icons.alternate_email,
                    title: 'Recovery email',
                    subtitle: s.recoveryEmail == null ? 'Not added' : '${s.recoveryEmail}${s.recoveryEmailVerified ? '' : ' (not verified)'}',
                    onTap: () => context.push(Routes.recovery),
                  ),
                  if (s.twoStepResetAt != null)
                    SettingsRow(
                      icon: Icons.hourglass_bottom,
                      color: const Color(0xFFF59E0B),
                      title: 'PIN reset pending',
                      subtitle: 'Your PIN is cleared on ${DateFormat('d MMM').format(s.twoStepResetAt!)}. Tap to cancel.',
                      onTap: () => _cancelReset(context, ref),
                    )
                  else
                    SettingsRow(icon: Icons.help_outline, title: 'I forgot my PIN', subtitle: 'Clear it after 7 days', onTap: () => _forgot(context, ref)),
                  SettingsRow(icon: Icons.lock_open_outlined, title: 'Turn off', color: theme.colorScheme.error, onTap: () => _turnOff(context, ref)),
                ]),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
                child: Text(
                  'Keep your PIN to yourself. ChitChat never asks for it in a message or a call.',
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
