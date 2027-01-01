import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/data/countries.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../data/auth_repository.dart';
import '../providers/auth_flow.dart';
import '../widgets/country_picker.dart';
import 'welcome_screen.dart' show ContentPadding;

/// Enter (or pick a remembered) phone number and request the SMS code.
class PhoneScreen extends ConsumerStatefulWidget {
  const PhoneScreen({super.key, this.newNumber = false});

  /// Opened from "Use different contact": start on number entry.
  final bool newNumber;
  @override
  ConsumerState<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends ConsumerState<PhoneScreen> {
  final _controller = TextEditingController();
  late Country _country = countryByCode(
    ref.read(localPrefsProvider).lastCountry ?? kDefaultCountryCode,
  );
  bool _sending = false;
  String? _error;
  late bool _useDifferent = widget.newNumber;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send(String e164) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final challenge = await ref.read(authRepositoryProvider).requestOtp(e164);
      await ref.read(localPrefsProvider).setLastCountry(_country.code);
      ref.read(pendingOtpProvider.notifier).set(challenge);
      if (mounted) context.push(Routes.otp);
    } on AppException catch (e) {
      setState(
        () => _error = e.retryAfterSeconds != null
            ? 'Please wait ${e.retryAfterSeconds}s before requesting another code.'
            : e.message,
      );
    } catch (e) {
      setState(() => _error = AppException.from(e).message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _submit() {
    final result = validatePhone(_country, _controller.text);
    if (result.error != null) {
      setState(() => _error = result.error);
      return;
    }
    _send(result.e164!);
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final known = ref.watch(localPrefsProvider).knownNumbers;
    final theme = Theme.of(context);
    final showKnown = known.isNotEmpty && !_useDifferent;

    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: SafeArea(
        child: ContentPadding(
          child: ListView(
            children: [
              Gap.h8,
              Text(
                showKnown ? 'Welcome back' : 'Enter your phone number',
                style: theme.textTheme.headlineSmall,
              ),
              Gap.h8,
              Text(
                showKnown
                    ? 'Continue with a number you used on this phone before.'
                    : '${brand.appName} will send a 6-digit code to your ChitChat app. It expires in 5 minutes.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Gap.h24,
              if (showKnown) ...[
                for (final number in known)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gap.sm),
                    child: Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: brand.primary.withValues(alpha: 0.1),
                          child: Icon(Icons.phone_iphone, color: brand.primary),
                        ),
                        title: Text(prettyPhone(number)),
                        subtitle: const Text('Tap to get a code'),
                        trailing: _sending
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator.adaptive(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.chevron_right),
                        onTap: _sending ? null : () => _send(number),
                      ),
                    ),
                  ),
                if (_error != null) _ErrorText(_error!),
                Gap.h8,
                TextButton(
                  onPressed: () => setState(() => _useDifferent = true),
                  child: const Text('Use a different number'),
                ),
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(Radii.md),
                      onTap: () async {
                        final c = await pickCountry(
                          context,
                          selected: _country,
                        );
                        if (c != null) setState(() => _country = c);
                      },
                      child: Container(
                        height: 52,
                        padding: const EdgeInsets.symmetric(horizontal: Gap.md),
                        decoration: BoxDecoration(
                          color: theme.inputDecorationTheme.fillColor,
                          borderRadius: BorderRadius.circular(Radii.md),
                        ),
                        child: Row(
                          children: [
                            Text(
                              _country.flag,
                              style: const TextStyle(fontSize: 22),
                            ),
                            Gap.w8,
                            Text(
                              '+${_country.dial}',
                              style: theme.textTheme.titleMedium,
                            ),
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
                    ),
                    Gap.w8,
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        autofocus: true,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [
                          AutofillHints.telephoneNumberNational,
                        ],
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[\d\s]')),
                          LengthLimitingTextInputFormatter(16),
                        ],
                        decoration: InputDecoration(
                          hintText: 'Phone number',
                          errorText: _error,
                        ),
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                  ],
                ),
                Gap.h8,
                Text(
                  _country.name,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Gap.h32,
                FilledButton(
                  onPressed: _sending ? null : _submit,
                  child: _sending
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2.4,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : const Text('Send code'),
                ),
                if (known.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => _useDifferent = false),
                    child: const Text('Back to saved numbers'),
                  ),
                Gap.h16,
                Text(
                  'The code appears as a ChitChat notification. Valid for 5 minutes.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Gap.sm),
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
