import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/data/countries.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/providers/auth_flow.dart';
import '../../auth/providers/session.dart';
import '../../auth/providers/session_actions.dart';
import '../../auth/screens/otp_screen.dart';
import '../../auth/widgets/country_picker.dart';
import '../../security/data/account_security.dart';

/// Settings > Account (RN AccountSettingsScreen): phone number and delete.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final brand = ref.watch(brandProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        children: [
          const SectionHeader('SECURITY'),
          ListTile(
            leading: const Icon(Icons.call_outlined),
            title: const Text('Phone number'),
            subtitle: Text(prettyPhone(me.phoneNumber)),
            trailing: Text('Change', style: TextStyle(color: Theme.of(context).colorScheme.primary)),
            onTap: () => context.push(Routes.changeNumber),
          ),
          ListTile(
            leading: const Icon(Icons.pin_outlined),
            title: const Text('Two-step verification'),
            subtitle: Text(ref.watch(securityStateProvider).value?.twoStepEnabled == true ? 'On' : 'Off. Add a PIN for new phones.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.twoStep),
          ),
          ListTile(
            leading: const Icon(Icons.lock_reset),
            title: const Text('Account recovery'),
            subtitle: const Text('Recovery email and ways back in'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.recovery),
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Security activity'),
            subtitle: const Text('Sign-ins and changes on your account'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.securityActivity),
          ),
          const SectionHeader('ACCOUNT'),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: AppColors.danger),
            title: const Text('Delete account', style: TextStyle(color: AppColors.danger)),
            subtitle: Text('Permanently delete your ${brand.appName} account'),
            onTap: () => _delete(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Delete account',
      message: 'This will permanently delete your account and all data. This action cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final done = await runWithProgress(context, () async {
      await ref.read(functionsApiProvider).deleteAccount();
      return true;
    }, label: 'Deleting account...');
    // The account is gone on the server; clear this device's session.
    if (done == true) await ref.read(sessionActionsProvider).signOut();
  }
}

/// Change number: enter the new number, then confirm the code sent to it.
class ChangeNumberScreen extends ConsumerStatefulWidget {
  const ChangeNumberScreen({super.key});

  @override
  ConsumerState<ChangeNumberScreen> createState() => _ChangeNumberScreenState();
}

class _ChangeNumberScreenState extends ConsumerState<ChangeNumberScreen> {
  final _controller = TextEditingController();
  late Country _country = countryByCode(ref.read(localPrefsProvider).lastCountry ?? kDefaultCountryCode);
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final result = validatePhone(_country, _controller.text);
    if (result.error != null) return setState(() => _error = result.error);
    if (result.e164 == ref.read(meProvider).phoneNumber) return setState(() => _error = 'This is already your number.');
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final challenge = await ref.read(authRepositoryProvider).requestNumberChange(result.e164!);
      ref.read(pendingOtpProvider.notifier).set(challenge);
      if (!mounted) return;
      final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (otpContext) => OtpScreen(
          changeNumber: true,
          onVerified: (c, code) async {
            await ref.read(authRepositoryProvider).confirmNumberChange(c, code);
            if (otpContext.mounted) Navigator.of(otpContext).pop(true);
          },
        ),
      ));
      if (changed == true && mounted) {
        showSnack(context, 'Your number is now ${prettyPhone(result.e164)}.');
        context.pop();
      }
    } on AppException catch (e) {
      setState(() => _error = e.retryAfterSeconds != null ? 'Please wait ${e.retryAfterSeconds}s before requesting another code.' : e.message);
    } catch (e) {
      setState(() => _error = AppException.from(e).message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Change number')),
      body: ListView(
        padding: const EdgeInsets.all(Gap.lg),
        children: [
          Text(
            'Your chats, groups and settings move to the new number. '
            'You will be signed out on your other devices.',
            style: theme.textTheme.bodyMedium,
          ),
          Gap.h24,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton(
                // In a Row: the theme's full-width minimum would be infinite.
                style: OutlinedButton.styleFrom(minimumSize: const Size(72, 52)),
                onPressed: () async {
                  final c = await pickCountry(context, selected: _country);
                  if (c != null) setState(() => _country = c);
                },
                child: Text('${_country.flag} +${_country.dial}'),
              ),
              Gap.w8,
              Expanded(
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d\s]')), LengthLimitingTextInputFormatter(16)],
                  decoration: InputDecoration(hintText: 'New phone number', errorText: _error),
                  onSubmitted: (_) => _send(),
                ),
              ),
            ],
          ),
          Gap.h24,
          FilledButton(
            onPressed: _sending ? null : _send,
            child: _sending ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator.adaptive(strokeWidth: 2)) : const Text('Send code'),
          ),
        ],
      ),
    );
  }
}
