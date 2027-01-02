import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../data/auth_repository.dart';
import '../../security/widgets/security_widgets.dart' show askPin;
import '../providers/auth_flow.dart';
import 'welcome_screen.dart' show ContentPadding;

/// 6-digit code entry with autofill, auto-submit and a resend countdown.
class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key, this.onVerified, this.changeNumber = false});

  /// Used by "change number": called with the code instead of signing in.
  final Future<void> Function(OtpChallenge challenge, String code)? onVerified;
  final bool changeNumber;

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  int _secondsLeft = 0;
  bool _verifying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startTimer(ref.read(pendingOtpProvider)?.resendAfter.inSeconds ?? 30);
    // Auto-fill if a push notification already delivered the code before
    // this screen opened (e.g. user tapped the notification from background).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final code = ref.read(pendingOtpCodeProvider);
      if (code != null && mounted) {
        ref.read(pendingOtpCodeProvider.notifier).clear();
        _controller.text = code;
        _verify(code);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Listen for the code arriving while this screen is already open
    // (foreground push). Riverpod ref.listen works in ConsumerState.
  }

  void _handleIncomingCode(String? _, String? next) {
    if (next != null && next.length == 6 && mounted && !_verifying) {
      ref.read(pendingOtpCodeProvider.notifier).clear();
      _controller.text = next;
      _verify(next);
    }
  }

  void _startTimer(int seconds) {
    _timer?.cancel();
    setState(() => _secondsLeft = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_secondsLeft <= 1) t.cancel();
      if (mounted) {
        setState(() => _secondsLeft = (_secondsLeft - 1).clamp(0, 999));
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _verify(String code) async {
    final challenge = ref.read(pendingOtpProvider);
    if (challenge == null || _verifying) return;
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      if (widget.onVerified != null) {
        await widget.onVerified!(challenge, code);
      } else {
        await ref.read(authRepositoryProvider).verifyOtp(challenge, code);
        // The router moves on (setup profile or chats) once the session updates.
      }
      ref.read(pendingOtpProvider.notifier).set(null);
    } on PinRequired catch (pending) {
      // Two-step verification: the code was right, now the PIN.
      if (!mounted) return;
      final repo = ref.read(authRepositoryProvider);
      final pin = await askPin(
        context,
        title: 'Enter your PIN',
        subtitle: 'Two-step verification is on for this number. Enter the 6-digit PIN you set.',
        onSubmit: (pin) async {
          try {
            await repo.completePinSignIn(pending, pin);
            return null;
          } on AppException catch (e) {
            return e.message;
          }
        },
      );
      if (pin == null) {
        _controller.clear();
        if (mounted) {
          setState(
            () => _error =
                'Sign-in was not finished. Request a new code to try again.',
          );
        }
      } else {
        ref.read(pendingOtpProvider.notifier).set(null);
      }
    } on AppException catch (e) {
      _controller.clear();
      setState(() => _error = e.message);
      _focus.requestFocus();
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _resend() async {
    final challenge = ref.read(pendingOtpProvider);
    if (challenge == null) return;
    try {
      final repo = ref.read(authRepositoryProvider);
      final next = widget.changeNumber
          ? await repo.requestNumberChange(challenge.phone)
          : await repo.requestOtp(challenge.phone);
      ref.read(pendingOtpProvider.notifier).set(next);
      _startTimer(next.resendAfter.inSeconds);
      setState(() => _error = null);
    } catch (e) {
      setState(() => _error = AppException.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Listen for OTP code arriving via push while this screen is open.
    ref.listen<String?>(pendingOtpCodeProvider, _handleIncomingCode);
    final challenge = ref.watch(pendingOtpProvider);
    final theme = Theme.of(context);
    if (challenge == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: TextButton(
            onPressed: () => context.go(Routes.start),
            child: const Text('Start again'),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: SafeArea(
        child: ContentPadding(
          child: ListView(
            children: [
              Gap.h8,
              Text('Verify your number', style: theme.textTheme.headlineSmall),
              Gap.h8,
              Text.rich(
                TextSpan(
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  children: [
                    const TextSpan(
                      text: 'We sent a 6-digit code to your ChitChat app on ',
                    ),
                    TextSpan(
                      text: prettyPhone(challenge.phone),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const TextSpan(
                      text: '. Check your notifications — tap the notification to fill it in automatically.',
                    ),
                  ],
                ),
              ),
              Gap.h32,
              _CodeBoxes(
                controller: _controller,
                focusNode: _focus,
                enabled: !_verifying,
                onCompleted: _verify,
              ),
              if (_error != null) ...[
                Gap.h12,
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              Gap.h24,
              if (_verifying)
                const Center(child: CircularProgressIndicator.adaptive())
              else
                Center(
                  child: _secondsLeft > 0
                      ? Text(
                          'Resend code in ${_secondsLeft}s',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      : TextButton.icon(
                          onPressed: _resend,
                          icon: const Icon(Icons.notifications_outlined),
                          label: const Text('Resend code'),
                        ),
                ),
              Gap.h8,
              Center(
                child: TextButton(
                  onPressed: () {
                    ref.read(pendingOtpProvider.notifier).set(null);
                    context.pop();
                  },
                  child: const Text('Wrong number?'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Six boxes over one hidden field, so paste and SMS autofill work.
class _CodeBoxes extends StatelessWidget {
  const _CodeBoxes({
    required this.controller,
    required this.focusNode,
    required this.onCompleted,
    required this.enabled,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onCompleted;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      alignment: Alignment.center,
      children: [
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(6, (i) {
              final char = i < value.text.length ? value.text[i] : '';
              final active = i == value.text.length && focusNode.hasFocus;
              return Container(
                width: 46,
                height: 56,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.inputDecorationTheme.fillColor,
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(
                    color: active
                        ? theme.colorScheme.primary
                        : Colors.transparent,
                    width: 1.6,
                  ),
                ),
                child: Text(char, style: theme.textTheme.headlineSmall),
              );
            }),
          ),
        ),
        Positioned.fill(
          child: Opacity(
            opacity: 0.01,
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              autofocus: true,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              showCursor: false,
              decoration: const InputDecoration(
                filled: false,
                border: InputBorder.none,
                counterText: '',
              ),
              onChanged: (v) {
                if (v.length == 6) onCompleted(v);
              },
            ),
          ),
        ),
      ],
    );
  }
}
