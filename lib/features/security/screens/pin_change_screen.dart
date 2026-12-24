import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../data/security_repository.dart';
import '../widgets/pin_code_field.dart';

/// Change an existing PIN — requires entering the old PIN first
class PinChangeScreen extends ConsumerStatefulWidget {
  const PinChangeScreen({super.key});

  @override
  ConsumerState<PinChangeScreen> createState() => _PinChangeScreenState();
}

class _PinChangeScreenState extends ConsumerState<PinChangeScreen>
    with SingleTickerProviderStateMixin {
  final GlobalKey<PinCodeFieldState> _fieldKey = GlobalKey();

  /// Stages: verifyOld → setNew → confirmNew
  _Stage _stage = _Stage.verifyOld;
  String? _newPin;
  bool _hasError = false;
  String _message = 'Enter your current PIN';
  late final AnimationController _anim;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      duration: const Duration(milliseconds: 350),
      vsync: this,
    )..forward();
    _fade = CurvedAnimation(parent: _anim, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Future<void> _onCompleted(String pin) async {
    switch (_stage) {
      case _Stage.verifyOld:
        final ok = await ref.read(securityRepositoryProvider).verifyPin(pin);
        if (ok) {
          _advance(_Stage.setNew, 'Enter your new PIN');
        } else {
          _showError('Incorrect PIN. Try again.');
        }

      case _Stage.setNew:
        _newPin = pin;
        _advance(_Stage.confirmNew, 'Confirm your new PIN');

      case _Stage.confirmNew:
        if (pin == _newPin) {
          await ref
              .read(securityRepositoryProvider)
              .setupPin(
                pin: _newPin!,
                enableBiometrics: await ref
                    .read(securityRepositoryProvider)
                    .isBiometricsEnabled(),
              );
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('PIN updated successfully')),
          );
          Navigator.of(context).pop(true);
        } else {
          _showError("PINs don't match. Start over.");
          await Future.delayed(const Duration(milliseconds: 700));
          _advance(_Stage.setNew, 'Enter your new PIN');
          _newPin = null;
        }
    }
  }

  void _advance(_Stage stage, String message) {
    setState(() {
      _stage = stage;
      _hasError = false;
      _message = message;
    });
    _anim.forward(from: 0);
    _fieldKey.currentState?.clear();
  }

  void _showError(String msg) {
    setState(() {
      _hasError = true;
      _message = msg;
    });
    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() => _hasError = false);
      _fieldKey.currentState?.clear();
    });
  }

  int get _pinLength {
    final settings = ref.read(securitySettingsProvider).value;
    return settings?.pinLength ?? 4;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Change PIN'),
      ),
      body: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  theme.colorScheme.primary.withValues(alpha: 0.1),
                  theme.colorScheme.secondary.withValues(alpha: 0.1),
                  theme.colorScheme.surface,
                ],
              ),
            ),
          ),
          SafeArea(
            child: FadeTransition(
              opacity: _fade,
              child: Column(
                children: [
                  const Spacer(),
                  // Step indicator
                  _StepIndicator(stage: _stage),
                  const SizedBox(height: Gap.xxxl),
                  // Lock icon
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          theme.colorScheme.primary,
                          theme.colorScheme.secondary,
                        ],
                      ),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: theme.colorScheme.primary.withValues(alpha: 0.3),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.lock_reset_rounded,
                      size: 44,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: Gap.xxxl),
                  // Message
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Text(
                      _message,
                      key: ValueKey(_message),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: _hasError ? theme.colorScheme.error : null,
                      ),
                    ),
                  ),
                  const SizedBox(height: Gap.xxxl),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
                    child: PinCodeField(
                      key: _fieldKey,
                      length: _pinLength,
                      onCompleted: _onCompleted,
                      obscureText: true,
                      error: _hasError,
                    ),
                  ),
                  const Spacer(flex: 2),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _Stage { verifyOld, setNew, confirmNew }

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({required this.stage});
  final _Stage stage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final steps = _Stage.values;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: steps.indexed.map((entry) {
        final (i, step) = entry;
        final done = step.index < stage.index;
        final active = step == stage;
        final color = done || active
            ? theme.colorScheme.primary
            : theme.colorScheme.outline.withValues(alpha: 0.3);
        return Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: active ? 28 : 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
            if (i < steps.length - 1) const SizedBox(width: 6),
          ],
        );
      }).toList(),
    );
  }
}
