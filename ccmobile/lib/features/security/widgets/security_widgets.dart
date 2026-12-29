import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/device/device_identity.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import 'package:flutter/services.dart';
import '../data/account_security.dart';

/// Rounded card with an optional tint, the building block of the privacy and security screens.
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.tint, this.padding = const EdgeInsets.all(Gap.lg), this.margin});
  final Widget child;
  final Color? tint;
  final EdgeInsets padding;
  final EdgeInsets? margin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      margin: margin ?? const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.md),
      padding: padding,
      decoration: BoxDecoration(
        color: tint?.withValues(alpha: dark ? 0.16 : 0.10) ?? theme.colorScheme.surfaceContainerHigh.withValues(alpha: dark ? 0.6 : 0.7),
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: (tint ?? theme.colorScheme.outlineVariant).withValues(alpha: tint == null ? 0.5 : 0.35)),
      ),
      child: child,
    );
  }
}

/// A grouped card of rows (settings style) with hairline dividers.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh.withValues(alpha: dark ? 0.6 : 0.7),
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1) Divider(height: 1, indent: 60, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
          ],
        ],
      ),
    );
  }
}

/// One row: tinted icon tile, title, subtitle and chevron.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.color,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = color ?? theme.colorScheme.primary;
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, size: 20, color: c),
      ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing ?? (onTap == null ? null : Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant)),
    );
  }
}

/// "New sign-in on iPhone 15 · Johannesburg. Was this you?" with the Secure my account action.
class SecurityAlertBanner extends ConsumerWidget {
  const SecurityAlertBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alert = ref.watch(openSecurityAlertProvider);
    if (alert == null) return const SizedBox.shrink();
    const amber = Color(0xFFF59E0B);
    final theme = Theme.of(context);
    return SoftCard(
      tint: amber,
      margin: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, Gap.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.shield_outlined, color: amber),
              Gap.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(alert.headline, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Gap.h4,
                    Text('Was this you? If not, secure your account now.', style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
          Gap.h12,
          Row(
            children: [
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40), backgroundColor: amber, foregroundColor: Colors.black),
                onPressed: () => secureMyAccountFlow(context, ref),
                child: const Text('Secure my account'),
              ),
              Gap.w8,
              TextButton(onPressed: () => context.push(Routes.securityActivity), child: const Text('Review')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Secure my account: sign out every other device, then offer a two-step PIN.
Future<void> secureMyAccountFlow(BuildContext context, WidgetRef ref) async {
  final ok = await confirm(
    context,
    title: 'Secure my account?',
    message: 'Every other phone and linked device is signed out right now. This device stays signed in. '
        'You can also turn on a two-step PIN so a stolen text message code is not enough to get in.',
    confirmLabel: 'Secure my account',
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  final thisId = (await ref.read(thisDeviceProvider.future)).id;
  if (!context.mounted) return;
  final count = await runWithProgress<int>(
    context,
    () => ref.read(accountSecurityRepositoryProvider).secureMyAccount(keepDeviceId: thisId),
    label: 'Signing out other devices…',
  );
  if (count == null || !context.mounted) return;
  showSnack(context, count == 0 ? 'No other devices were signed in.' : '$count other ${count == 1 ? 'device was' : 'devices were'} signed out.');
  final state = ref.read(securityStateProvider).value;
  if (state != null && !state.twoStepEnabled && context.mounted) {
    final turnOn = await confirm(
      context,
      title: 'Add a two-step PIN?',
      message: 'With a PIN, someone who gets your text message code still cannot register your number on another phone.',
      confirmLabel: 'Set a PIN',
    );
    if (turnOn && context.mounted) context.push(Routes.twoStep);
  }
}

/// A full-page 6-digit PIN prompt. [onSubmit] returns an error message to show
/// (the field shakes and clears) or null to accept; then the page pops with the PIN.
class PinPromptPage extends StatefulWidget {
  const PinPromptPage({super.key, required this.title, required this.subtitle, this.onSubmit, this.icon = Icons.lock_outline});
  final String title;
  final String subtitle;
  final IconData icon;
  final Future<String?> Function(String pin)? onSubmit;

  @override
  State<PinPromptPage> createState() => _PinPromptPageState();
}

class _PinPromptPageState extends State<PinPromptPage> {
  final _field = GlobalKey<SixDigitFieldState>();
  String? _error;
  bool _busy = false;

  Future<void> _done(String pin) async {
    if (_busy) return;
    final submit = widget.onSubmit;
    if (submit == null) return Navigator.of(context).pop(pin);
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await submit(pin);
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop(pin);
    setState(() {
      _busy = false;
      _error = error;
    });
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _field.currentState?.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Gap.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
                    child: Icon(widget.icon, size: 34, color: theme.colorScheme.primary),
                  ),
                  Gap.h24,
                  Text(widget.title, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
                  Gap.h8,
                  Text(widget.subtitle, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  Gap.h32,
                  SixDigitField(key: _field, enabled: !_busy, error: _error != null, onCompleted: _done),
                  if (_error != null) ...[
                    Gap.h16,
                    Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  if (_busy) ...[Gap.h24, const CircularProgressIndicator.adaptive()],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a [PinPromptPage]; returns the PIN, or null when the person goes back.
Future<String?> askPin(
  BuildContext context, {
  required String title,
  required String subtitle,
  Future<String?> Function(String pin)? onSubmit,
}) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => PinPromptPage(title: title, subtitle: subtitle, onSubmit: onSubmit)));

/// Six digit boxes over one text field (paste, autofill and the number keyboard all work).
class SixDigitField extends StatefulWidget {
  const SixDigitField({super.key, required this.onCompleted, this.enabled = true, this.error = false});
  final ValueChanged<String> onCompleted;
  final bool enabled;
  final bool error;

  @override
  State<SixDigitField> createState() => SixDigitFieldState();
}

class SixDigitFieldState extends State<SixDigitField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void clear() {
    _controller.clear();
    if (mounted) {
      setState(() {});
      _focus.requestFocus();
    }
  }

  void _changed(String v) {
    setState(() {});
    if (v.length == 6) widget.onCompleted(v);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = _controller.text;
    final border = widget.error ? theme.colorScheme.error : theme.colorScheme.outline.withValues(alpha: 0.4);
    return Stack(
      alignment: Alignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < 6; i++)
              Container(
                width: 46,
                height: 56,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: i == text.length && _focus.hasFocus ? theme.colorScheme.primary : border, width: 2),
                ),
                child: i < text.length ? Container(width: 12, height: 12, decoration: BoxDecoration(color: theme.colorScheme.onSurface, shape: BoxShape.circle)) : null,
              ),
          ],
        ),
        // The real field sits on top, invisible, so taps focus it.
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              autofocus: true,
              enabled: widget.enabled,
              keyboardType: TextInputType.number,
              maxLength: 6,
              enableInteractiveSelection: false,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(counterText: ''),
              onChanged: _changed,
            ),
          ),
        ),
      ],
    );
  }
}
