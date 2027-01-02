import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';

import '../../../core/theme/app_spacing.dart';
import '../data/security_repository.dart';
import '../widgets/pin_code_field.dart';

/// PIN setup screen for onboarding or settings
/// Allows user to create a 4 or 6 digit PIN to secure the app
class PinSetupScreen extends ConsumerStatefulWidget {
  const PinSetupScreen({super.key, this.isOnboarding = false});

  final bool isOnboarding;

  @override
  ConsumerState<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends ConsumerState<PinSetupScreen>
    with SingleTickerProviderStateMixin {
  final GlobalKey<PinCodeFieldState> _pinFieldKey = GlobalKey();
  String? _firstPin;
  bool _isConfirming = false;
  bool _hasError = false;
  String _message = 'Create a secure PIN to protect your chats';
  int _pinLength = 4; // Default to 4 digits
  bool _enableBiometrics = false;
  bool _biometricsAvailable = false;
  late final AnimationController _animController;
  late final Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOut,
    );
    _animController.forward();
    _checkBiometrics();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _checkBiometrics() async {
    final auth = LocalAuthentication();
    try {
      final available =
          await auth.canCheckBiometrics || await auth.isDeviceSupported();
      if (mounted) {
        setState(() {
          _biometricsAvailable = available;
          _enableBiometrics = available; // Enable by default if available
        });
      }
    } catch (e) {
      // Biometrics not available
    }
  }

  Future<void> _onPinCompleted(String pin) async {
    if (!_isConfirming) {
      // First PIN entry
      setState(() {
        _firstPin = pin;
        _isConfirming = true;
        _hasError = false;
        _message = 'Confirm your PIN';
      });
      await _animController.forward(from: 0);
      _pinFieldKey.currentState?.clear();
    } else {
      // Confirmation PIN entry
      if (pin == _firstPin) {
        // PINs match - save and proceed
        await _savePin(pin);
      } else {
        // PINs don't match
        setState(() {
          _hasError = true;
          _message = 'PINs don\'t match. Try again.';
        });
        await Future.delayed(const Duration(milliseconds: 500));
        setState(() {
          _isConfirming = false;
          _firstPin = null;
          _hasError = false;
          _message = 'Create a secure PIN to protect your chats';
        });
        await _animController.forward(from: 0);
        _pinFieldKey.currentState?.clear();
      }
    }
  }

  Future<void> _savePin(String pin) async {
    try {
      await ref
          .read(securityRepositoryProvider)
          .setupPin(pin: pin, enableBiometrics: _enableBiometrics);

      if (!mounted) return;

      // Show success animation
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _SuccessDialog(
          hasBiometrics: _enableBiometrics,
          isOnboarding: widget.isOnboarding,
        ),
      );

      if (!mounted) return;
      context.pop(true); // Return true to indicate PIN was set
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed to save PIN: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(widget.isOnboarding ? 'Secure Your App' : 'Create PIN'),
      ),
      body: Stack(
        children: [
          // Gradient background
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
          // Content
          SafeArea(
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(Gap.xl),
                child: Column(
                  children: [
                    const SizedBox(height: Gap.xxxl),
                    // Icon
                    Container(
                      width: 100,
                      height: 100,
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
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Icon(
                        _isConfirming
                            ? Icons.check_circle_outline_rounded
                            : Icons.lock_outline_rounded,
                        size: 50,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: Gap.xxxl),
                    // Message
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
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
                    const SizedBox(height: Gap.lg),
                    if (!_isConfirming)
                      Text(
                        'You\'ll need this PIN every time you open ChitChat',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    const SizedBox(height: Gap.xxxl),
                    // PIN input
                    PinCodeField(
                      key: _pinFieldKey,
                      length: _pinLength,
                      onCompleted: _onPinCompleted,
                      obscureText: true,
                      error: _hasError,
                    ),
                    const SizedBox(height: Gap.xl),
                    // PIN length toggle
                    if (!_isConfirming)
                      _GlassCard(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'PIN Length',
                              style: theme.textTheme.bodyLarge,
                            ),
                            SegmentedButton<int>(
                              segments: const [
                                ButtonSegment(value: 4, label: Text('4')),
                                ButtonSegment(value: 6, label: Text('6')),
                              ],
                              selected: {_pinLength},
                              onSelectionChanged: (Set<int> selected) {
                                setState(() {
                                  _pinLength = selected.first;
                                });
                                _pinFieldKey.currentState?.clear();
                              },
                            ),
                          ],
                        ),
                      ),
                    if (!_isConfirming) const SizedBox(height: Gap.md),
                    // Biometrics toggle
                    if (_biometricsAvailable && !_isConfirming)
                      _GlassCard(
                        child: Row(
                          children: [
                            Icon(
                              Icons.fingerprint_rounded,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: Gap.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Enable Biometrics',
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    'Use fingerprint or face ID',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: _enableBiometrics,
                              onChanged: (value) {
                                setState(() {
                                  _enableBiometrics = value;
                                });
                              },
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: Gap.xxxl),
                    // Info
                    _InfoBanner(
                      icon: Icons.info_outline_rounded,
                      text: 'Make sure you remember your PIN. You\'ll need it to unlock ChitChat.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.lg),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.all(Gap.lg),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(
              color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
              width: 1.5,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(Gap.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.3),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SuccessDialog extends StatefulWidget {
  const _SuccessDialog({
    required this.hasBiometrics,
    required this.isOnboarding,
  });

  final bool hasBiometrics;
  final bool isOnboarding;

  @override
  State<_SuccessDialog> createState() => _SuccessDialogState();
}

class _SuccessDialogState extends State<_SuccessDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _scaleAnimation = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.elasticOut));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.xl),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            padding: const EdgeInsets.all(Gap.xl),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(Radii.xl),
              border: Border.all(
                color: theme.colorScheme.outline.withValues(alpha: 0.2),
                width: 1.5,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ScaleTransition(
                  scale: _scaleAnimation,
                  child: Container(
                    width: 80,
                    height: 80,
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
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 50,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: Gap.xl),
                Text(
                  'PIN Created!',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: Gap.sm),
                Text(
                  widget.hasBiometrics
                      ? 'Your app is now secured with PIN and biometrics'
                      : 'Your app is now secured with PIN',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: Gap.xl),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                  ),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
