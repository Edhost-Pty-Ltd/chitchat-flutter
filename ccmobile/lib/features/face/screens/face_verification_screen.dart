import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/config/test_accounts.dart';
import '../../../core/device/device_identity.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/storage/local_db.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../auth/providers/session_actions.dart';
import '../../auth/widgets/brand_backdrop.dart';
import '../data/face_api.dart';
import '../data/face_capture.dart';

enum _Phase { checking, ready, enrolling, verifying, saving, confirming, done }

/// The login face check after the OTP, same flow as the RN FaceEnrollment
/// screen in recovery mode:
///   • face registered → liveness on the phone → the server matches the live
///     face against the stored reference → receipt → this sign-in unlocks;
///   • no face yet → enrol (two live scans that must match each other) →
///     store the reference → the same server match → unlock.
/// The router moves on to Chats (or profile setup for a new account) as soon
/// as the refreshed token carries the verified sign-in.
class FaceVerificationScreen extends ConsumerStatefulWidget {
  const FaceVerificationScreen({super.key});

  @override
  ConsumerState<FaceVerificationScreen> createState() =>
      _FaceVerificationScreenState();
}

class _FaceVerificationScreenState
    extends ConsumerState<FaceVerificationScreen> {
  /// RN verifyFace threshold (FaceAISDK demo default).
  static const _sameFaceThreshold = 0.83;

  final _capture = FaceCapture();
  _Phase _phase = _Phase.checking;
  String _status = 'Checking your account…';
  bool _needsSetup = false;
  bool _locked = false;
  String? _statusError;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    // Test accounts bypass face verification entirely.
    final user = ref.read(firebaseAuthProvider).currentUser;
    // Not after a report: then even a test number does the real scan, the
    // only thing that clears the server's recheck (confirmFaceVerification).
    if (user != null &&
        !faceRecheckNotice(ref.read(localDbProvider), user.uid) &&
        TestAccounts.shouldSkipFaceVerification(user.phoneNumber ?? '')) {
      debugPrint(
        '[FaceVerification] Test account detected: ${user.phoneNumber}',
      );
      setState(() {
        _phase = _Phase.confirming;
        _status = 'Verifying test account…';
      });
      // Call confirmFaceVerification with a sentinel receipt so the server
      // stamps the verified claim, then force-refresh so the router navigates.
      try {
        await ref
            .read(functionsApiProvider)
            .confirmFaceVerification('test-bypass');
      } catch (_) {
        // If the server rejects the sentinel that is fine — force-refresh
        // the token anyway so the router can proceed.
      }
      await ref.read(firebaseAuthProvider).currentUser?.getIdToken(true);
      if (!mounted) return;
      setState(() {
        _phase = _Phase.done;
        _status = 'Verified ✓';
      });
      HapticFeedback.mediumImpact();
      return;
    }

    setState(() {
      _phase = _Phase.checking;
      _status = 'Checking your account…';
      _statusError = null;
    });
    try {
      final s = await ref.read(faceApiProvider).status();
      if (!mounted) return;
      setState(() {
        _needsSetup = !s.enrolled;
        _locked = s.locked;
        _phase = _Phase.ready;
        _status = s.enrolled
            ? 'Ready for secure face check'
            : 'Set up your face to continue';
      });
    } on FaceApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.ready;
        _statusError = faceServerErrorCopy[e.error] ?? 'Could not reach the face service. Check your connection and try again.';
        _status = 'Ready to try again';
      });
    }
  }

  void _set(_Phase phase, String status) {
    if (!mounted) return;
    setState(() {
      _phase = phase;
      _status = status;
    });
  }

  Future<void> _begin() async {
    final device = await ref.read(thisDeviceProvider.future);
    if (!mounted) return;
    if (!device.isPhysical) {
      await showAlert(
        context,
        title: 'Face SDK unavailable',
        message: 'Face registration requires a physical iOS or Android device.',
      );
      return;
    }
    final brand = ref.read(brandProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    try {
      if (_needsSetup) {
        await _setUpFace(brand.accent, dark);
      } else {
        _set(_Phase.verifying, 'Follow the on-screen liveness prompts…');
        final live = await _capture.capture(
          context,
          motions: 3,
          accent: brand.accent,
          dark: dark,
          title: 'Verify your identity',
        );
        final outcome = await _completeLogin(
          LiveFace(
            feature: live.feature,
            imageBase64: live.imageBase64,
            livenessCode: 10,
          ),
        );
        if (outcome == _LoginOutcome.notEnrolled && mounted) {
          setState(() {
            _needsSetup = true;
            _phase = _Phase.ready;
            _status = 'Set up your face to continue';
          });
          await showAlert(
            context,
            title: 'Add your face',
            message: 'This account has no face registered yet. Tap "Set up my face" to add it and finish signing in.',
          );
        }
      }
    } on FaceCaptureException catch (e) {
      if (!mounted) return;
      _set(
        _Phase.ready,
        e.cancelled ? 'Face verification was cancelled' : 'Ready to try again',
      );
      if (!e.cancelled) {
        await showAlert(
          context,
          title: 'Face check failed',
          message: e.message,
        );
      }
    } catch (e) {
      if (!mounted) return;
      _set(_Phase.ready, 'Ready to try again');
      final message = e is FaceApiError
          ? (faceServerErrorCopy[e.error] ??
                e.hint ??
                'The secure face check could not be completed.')
          : AppException.from(e).message;
      await showAlert(
        context,
        title: _needsSetup ? 'Face setup failed' : 'Face check failed',
        message: message,
      );
      if (e is FaceApiError && e.error == 'locked') {
        setState(() => _locked = true);
      }
    }
  }

  /// First-time setup: enrolment scan, then a second live scan that must be
  /// the same person (what FaceAISDK's faceVerify code 1 meant in RN).
  Future<void> _setUpFace(Color accent, bool dark) async {
    _set(_Phase.enrolling, 'Opening enrollment camera…');
    final enrolled = await _capture.capture(
      context,
      motions: 3,
      accent: accent,
      dark: dark,
      title: 'Enroll your face',
    );
    if (!mounted) return;
    _set(_Phase.verifying, 'Now complete the live anti-spoofing check…');
    final verified = await _capture.capture(
      context,
      motions: 3,
      accent: accent,
      dark: dark,
      title: 'Live check',
    );
    final similarity = await _capture.similarity(
      enrolled.feature,
      verified.feature,
    );
    if (similarity < _sameFaceThreshold) {
      throw const FaceCaptureException(
        'The live face did not match the face just enrolled. Start again and use the same person.',
      );
    }
    final live = LiveFace(
      feature: verified.feature,
      imageBase64: verified.imageBase64,
      livenessCode: 1,
    );

    _set(_Phase.saving, 'Encrypting your face reference…');
    try {
      await ref
          .read(faceApiProvider)
          .enroll(referenceFeature: enrolled.feature, verified: live);
    } on FaceApiError catch (e) {
      if (e.error != 'already_enrolled') rethrow;
      // A face exists after all: verify against it instead of adding one.
      if (!mounted) return;
      setState(() {
        _needsSetup = false;
        _phase = _Phase.ready;
        _status = 'Your account already has a face. Verify to continue.';
      });
      await showAlert(
        context,
        title: 'Face already registered',
        message: 'This account already has a face. Tap Begin secure scan to verify it.',
      );
      return;
    }
    // The same server-side match as every login, with the capture that
    // passed the live check (no third scan).
    _set(_Phase.verifying, 'Matching your face on the secure server…');
    await _completeLogin(live);
  }

  Future<_LoginOutcome> _completeLogin(LiveFace live) async {
    _set(_Phase.verifying, 'Matching your face on the secure server…');
    final match = await ref.read(faceApiProvider).verifyLogin(live);
    switch (match) {
      case FaceApiError(error: 'not_enrolled'):
        return _LoginOutcome.notEnrolled;
      case FaceApiError():
        throw match;
      case FaceNotMatched():
        throw const FaceCaptureException(
          'Your face did not match the face registered for this number.',
        );
      case FaceMatched(:final receipt):
        _set(_Phase.confirming, 'Confirming your sign-in…');
        await ref.read(functionsApiProvider).confirmFaceVerification(receipt);
        _set(_Phase.done, 'Identity verified');
        HapticFeedback.mediumImpact();
        // The new claim arrives with a fresh token; the router then leaves.
        await ref.read(firebaseAuthProvider).currentUser?.getIdToken(true);
        return _LoginOutcome.done;
    }
  }

  Future<void> _useAnotherNumber() async {
    await ref.read(sessionActionsProvider).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final user = ref.watch(authUserProvider).value;
    final busy = _phase != _Phase.ready && _phase != _Phase.done;
    final done = _phase == _Phase.done;

    // Sent here because someone reported this account (onReportCreated).
    final reported =
        user != null && faceRecheckNotice(ref.watch(localDbProvider), user.uid);
    final title = done
        ? 'Welcome back'
        : (_needsSetup ? 'Add your face to continue' : 'Verify your identity');
    final subtitle = done
        ? 'Your face was verified and you are now signed in. Your ChitChat session is secure.'
        : reported && !_needsSetup
        ? 'Your account was reported. To keep using ChitChat, confirm you are the account holder with a quick face scan.'
        : _needsSetup
        ? 'This account has no face registered yet. Scan your face once to secure it: the camera enrolls your face, asks for two quick movements, then the secure server confirms the match and signs you in.'
        : 'The camera will perform a liveness check to confirm you are the account holder before granting access.';
    final button = switch (_phase) {
      _Phase.checking => 'Checking your account…',
      _Phase.enrolling => 'Opening enrollment camera…',
      _Phase.verifying => 'Running anti-spoofing…',
      _Phase.saving => 'Securing face reference…',
      _Phase.confirming => 'Confirming your sign-in…',
      _Phase.done => 'Identity verified',
      _Phase.ready => _needsSetup ? 'Set up my face' : 'Begin secure scan',
    };

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: BrandBackdrop(accent: brand.accent)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 32),
                  Center(
                    child: _FaceBadge(
                      active: busy,
                      done: done,
                      accent: brand.accent,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                  Gap.h12,
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Text(
                      subtitle,
                      key: ValueKey(subtitle),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 15,
                        height: 1.4,
                      ),
                    ),
                  ),
                  if (user?.phoneNumber != null) ...[
                    Gap.h8,
                    Text(
                      prettyPhone(user!.phoneNumber!),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (!done && !busy) const _Tips(),
                  if (_statusError != null) ...[
                    Gap.h12,
                    Text(
                      _statusError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFFFB4AB)),
                    ),
                  ],
                  if (_locked) ...[
                    Gap.h12,
                    const Text(
                      'Too many failed face checks. Contact support to unlock your account.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFFFB4AB)),
                    ),
                  ],
                  Gap.h16,
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      _status,
                      key: ValueKey(_status),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.7),
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Gap.h12,
                  PressScale(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: brand.primary,
                        minimumSize: const Size.fromHeight(56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: busy || done || _locked
                          ? null
                          : (_statusError != null ? _checkStatus : _begin),
                      child: busy
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator.adaptive(
                                    strokeWidth: 2.2,
                                    valueColor: AlwaysStoppedAnimation(
                                      brand.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Flexible(
                                  child: Text(
                                    button,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            )
                          : Text(_statusError != null ? 'Try again' : button),
                    ),
                  ),
                  Gap.h8,
                  TextButton(
                    onPressed: busy ? null : _useAnotherNumber,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white.withValues(alpha: 0.85),
                    ),
                    child: const Text('Use a different number'),
                  ),
                  Gap.h12,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _LoginOutcome { done, notEnrolled }

/// RN "BEFORE YOU START" list.
class _Tips extends StatelessWidget {
  const _Tips();

  @override
  Widget build(BuildContext context) {
    const tips = [
      (
        Icons.wb_sunny_outlined,
        'Find soft, even lighting — avoid strong backlight',
      ),
      (Icons.smartphone_outlined, 'Hold your phone at eye level'),
      (
        Icons.sentiment_satisfied_alt_outlined,
        'Follow the quick movement prompts when asked',
      ),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'BEFORE YOU START',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          Gap.h12,
          for (final (icon, text) in tips)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Icon(icon, color: Colors.white, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Face glyph in a ring that pulses while a scan or server check runs.
class _FaceBadge extends StatefulWidget {
  const _FaceBadge({
    required this.active,
    required this.done,
    required this.accent,
  });
  final bool active;
  final bool done;
  final Color accent;

  @override
  State<_FaceBadge> createState() => _FaceBadgeState();
}

class _FaceBadgeState extends State<_FaceBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.done ? const Color(0xFF22C55E) : widget.accent;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) {
        final t = widget.active
            ? Curves.easeInOut.transform(_pulse.value)
            : 0.0;
        return Container(
          width: 128,
          height: 128,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: 0.16),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.25 + 0.3 * t),
                blurRadius: 24 + 24 * t,
                spreadRadius: 2 + 6 * t,
              ),
            ],
            border: Border.all(color: color.withValues(alpha: 0.7), width: 2),
          ),
          child: child,
        );
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Icon(
          widget.done ? Icons.verified_rounded : Icons.face_retouching_natural,
          key: ValueKey(widget.done),
          size: 64,
          color: Colors.white,
        ),
      ),
    );
  }
}
