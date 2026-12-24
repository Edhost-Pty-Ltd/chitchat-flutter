import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../../../core/theme/app_spacing.dart';
import '../data/security_repository.dart';
import '../widgets/pin_code_field.dart';

/// PIN entry screen for unlocking the app
/// Shows when app launches and PIN is enabled
class PinEntryScreen extends ConsumerStatefulWidget {
  const PinEntryScreen({super.key});

  @override
  ConsumerState<PinEntryScreen> createState() => _PinEntryScreenState();
}

class _PinEntryScreenState extends ConsumerState<PinEntryScreen>
    with SingleTickerProviderStateMixin {
  final GlobalKey<PinCodeFieldState> _pinFieldKey = GlobalKey();
  bool _hasError = false;
  int _attemptsLeft = 5;
  bool _isLocked = false;
  String _message = 'Enter your PIN to unlock';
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
    _tryBiometrics();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _tryBiometrics() async {
    final securityRepo = ref.read(securityRepositoryProvider);
    final biometricsEnabled = await securityRepo.isBiometricsEnabled();

    if (!biometricsEnabled) return;

    try {
      final auth = LocalAuthentication();
      final canAuth =
          await auth.canCheckBiometrics || await auth.isDeviceSupported();

      if (!canAuth || !mounted) return;

      final authenticated = await auth.authenticate(
        localizedReason: 'Unlock ChitChat',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: true,
        ),
      );

      if (authenticated && mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      // Biometric auth failed or cancelled
    }
  }

  Future<void> _onPinCompleted(String pin) async {
    final securityRepo = ref.read(securityRepositoryProvider);
    final isCorrect = await securityRepo.verifyPin(pin);

    if (isCorrect) {
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _attemptsLeft--;
        _hasError = true;

        if (_attemptsLeft <= 0) {
          _isLocked = true;
          _message = 'Too many attempts. Try again in 1 minute.';
          Future.delayed(const Duration(minutes: 1), () {
            if (mounted) {
              setState(() {
                _attemptsLeft = 5;
                _isLocked = false;
                _message = 'Enter your PIN to unlock';
              });
            }
          });
        } else {
          _message = 'Incorrect PIN. $_attemptsLeft attempts left';
        }
      });

      await Future.delayed(const Duration(milliseconds: 500));

      if (!_isLocked) {
        setState(() {
          _hasError = false;
        });
        _pinFieldKey.currentState?.clear();
      }
    }
  }

  Future<void> _useBiometrics() async {
    try {
      final auth = LocalAuthentication();
      final authenticated = await auth.authenticate(
        localizedReason: 'Unlock ChitChat',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: true,
        ),
      );

      if (authenticated && mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Biometric authentication failed')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final securitySettings = ref.watch(securitySettingsProvider);
    final biometricsEnabled =
        securitySettings.value?.biometricsEnabled ?? false;
    final pinLength = securitySettings.value?.pinLength ?? 4;

    return Scaffold(
      body: Stack(
        children: [
          // Gradient background
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  theme.colorScheme.primary,
                  theme.colorScheme.primary.withValues(alpha: 0.8),
                  theme.colorScheme.surface,
                ],
              ),
            ),
          ),
          // Content
          SafeArea(
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: Column(
                children: [
                  const Spacer(),
                  // Logo/Icon
                  Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.2),
                          blurRadius: 30,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.lock_rounded,
                      size: 60,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: Gap.xxxl),
                  // App name
                  Text(
                    'ChitChat',
                    style: theme.textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: Gap.lg),
                  // Message
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: Text(
                      _message,
                      key: ValueKey(_message),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: _hasError
                            ? theme.colorScheme.error
                            : Colors.white.withValues(alpha: 0.9),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(height: Gap.xxxl),
                  // PIN input
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
                    child: PinCodeField(
                      key: _pinFieldKey,
                      length: pinLength,
                      onCompleted: _onPinCompleted,
                      obscureText: true,
                      enabled: !_isLocked,
                      error: _hasError,
                    ),
                  ),
                  const SizedBox(height: Gap.xl),
                  // Biometrics button
                  if (biometricsEnabled && !_isLocked)
                    TextButton.icon(
                      onPressed: _useBiometrics,
                      icon: const Icon(Icons.fingerprint_rounded, size: 32),
                      label: const Text('Use Biometrics'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: Gap.xl,
                          vertical: Gap.md,
                        ),
                      ),
                    ),
                  const Spacer(flex: 2),
                  // Footer
                  if (_isLocked)
                    _GlassCard(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.timer_rounded,
                            color: theme.colorScheme.error,
                          ),
                          const SizedBox(width: Gap.sm),
                          Text(
                            'App locked. Wait 1 minute.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: Gap.xl),
                ],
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
            color: Colors.white.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.3),
              width: 1.5,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
