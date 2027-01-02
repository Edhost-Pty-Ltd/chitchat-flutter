import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/auth_repository.dart';
import '../providers/auth_flow.dart';
import '../widgets/brand_backdrop.dart';

typedef _Feature = ({IconData icon, String label, Color color});

// RN QuickSignInScreen BUSINESS_FEATURES / MESSENGER_FEATURES, without
// "Teams", which this app does not have yet.
const List<_Feature> _businessFeatures = [
  (icon: Icons.forum_rounded, label: 'Messaging', color: Color(0xFF38BDF8)),
  (
    icon: Icons.videocam_rounded,
    label: 'Video Calls',
    color: Color(0xFF818CF8),
  ),
  (icon: Icons.mic_rounded, label: 'Voice', color: Color(0xFF34D399)),
  (icon: Icons.storefront_rounded, label: 'Catalog', color: Color(0xFFFB923C)),
  (icon: Icons.campaign_rounded, label: 'Broadcast', color: Color(0xFFF472B6)),
  (
    icon: Icons.calendar_month_rounded,
    label: 'Meetings',
    color: Color(0xFFA78BFA),
  ),
  (icon: Icons.donut_large_rounded, label: 'Status', color: Color(0xFFFCD34D)),
  (
    icon: Icons.verified_user_rounded,
    label: 'Face Login',
    color: Color(0xFF67E8F9),
  ),
  (icon: Icons.notifications_rounded, label: 'Push', color: Color(0xFFFCA5A5)),
];
const List<_Feature> _messengerFeatures = [
  (icon: Icons.forum_rounded, label: 'Messaging', color: Color(0xFF38BDF8)),
  (icon: Icons.videocam_rounded, label: 'Video', color: Color(0xFF818CF8)),
  (icon: Icons.mic_rounded, label: 'Voice', color: Color(0xFF34D399)),
  (icon: Icons.donut_large_rounded, label: 'Status', color: Color(0xFFFCD34D)),
  (
    icon: Icons.calendar_month_rounded,
    label: 'Meetings',
    color: Color(0xFFA78BFA),
  ),
  (icon: Icons.people_rounded, label: 'Contacts', color: Color(0xFF6EE7B7)),
  (
    icon: Icons.verified_user_rounded,
    label: 'Face Login',
    color: Color(0xFF67E8F9),
  ),
  (icon: Icons.notifications_rounded, label: 'Push', color: Color(0xFFFCA5A5)),
];

/// Second screen, after the terms (RN QuickSignInScreen): "Continue with this
/// number" for a number used on this phone before, or a different one.
/// The brand and features sit at the top; every button is at the bottom.
class QuickSignInScreen extends ConsumerStatefulWidget {
  const QuickSignInScreen({super.key});

  @override
  ConsumerState<QuickSignInScreen> createState() => _QuickSignInScreenState();
}

class _QuickSignInScreenState extends ConsumerState<QuickSignInScreen>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..forward();
  late final AnimationController _breathe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat(reverse: true);
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  )..repeat();
  late List<String> _known = ref.read(localPrefsProvider).knownNumbers;
  late String? _selected = _known.firstOrNull;
  bool _sending = false;
  String? _error;

    @override
  void initState() {
    super.initState();
    _loadOtherApp();
  }

  /// Numbers signed in on ChitChat / ChitChat Business on this phone.
  Future<void> _loadOtherApp() async {
    final all = await ref.read(localPrefsProvider).knownNumbersWithOtherApp();
    if (!mounted || all.length == _known.length) return;
    setState(() {
      _known = all;
      _selected ??= all.firstOrNull;
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    _breathe.dispose();
    _pulse.dispose();
    super.dispose();
  }

  Animation<double> _interval(
    double from,
    double to, [
    Curve curve = Curves.easeOutCubic,
  ]) => CurvedAnimation(
    parent: _intro,
    curve: Interval(from, to.clamp(0.0, 1.0), curve: curve),
  );

  Widget _rise(double from, Widget child) {
    final a = _interval(from, from + 0.35);
    return FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.2),
          end: Offset.zero,
        ).animate(a),
        child: child,
      ),
    );
  }

  Future<void> _continue() async {
    final number = _selected;
    if (number == null || _sending) return;
    HapticFeedback.lightImpact();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final auth = ref.read(authRepositoryProvider);
      final currentUser = ref.read(firebaseAuthProvider).currentUser;
      // If the user is already signed in (same or other app) with this number,
      // switch apps directly — no OTP needed.
      final isAlreadySignedIn =
          currentUser != null &&
          !currentUser.isAnonymous &&
          ref.read(localPrefsProvider).lastAppForNumber(number) != null;
      if (isAlreadySignedIn) {
        await auth.switchApp();
        // The router watches session state and navigates automatically —
        // to profile setup if new, to chats if existing account.
      } else {
        final challenge = await auth.requestOtp(number);
        ref.read(pendingOtpProvider.notifier).set(challenge);
        if (mounted) context.push(Routes.otp);
      }
    } on AppException catch (e) {
      HapticFeedback.heavyImpact();
      setState(
        () => _error = e.retryAfterSeconds != null
            ? 'Please wait ${e.retryAfterSeconds}s before requesting another code.'
            : e.message,
      );
    } catch (e) {
      HapticFeedback.heavyImpact();
      setState(() => _error = AppException.from(e).message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _chooseSaved() async {
    final picked = await showChoiceSheet<String>(
      context,
      title: 'Numbers used on this phone',
      choices: [
        for (final n in _known)
          Choice(
            'use:$n',
            '${n == _selected ? '✓  ' : ''}${prettyPhone(n)}',
            icon: Icons.phone_iphone,
          ),
        if (_selected != null)
          Choice(
            'forget:$_selected',
            'Forget ${prettyPhone(_selected)}',
            icon: Icons.delete_outline,
            destructive: true,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    final number = picked.substring(picked.indexOf(':') + 1);
    if (picked.startsWith('use:')) {
      HapticFeedback.selectionClick();
      setState(() => _selected = number);
      return;
    }
        await ref.read(localPrefsProvider).forgetNumber(number);
    final all = await ref.read(localPrefsProvider).knownNumbersWithOtherApp();
    if (!mounted) return;
    setState(() {
      _known = all;
      _selected = _known.firstOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final features = brand.isBusiness ? _businessFeatures : _messengerFeatures;
    final selected = _selected;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF061730),
        body: Stack(
          children: [
            Positioned.fill(child: BrandBackdrop(accent: brand.accent)),
            SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    children: [
                      // ── Top: brand and features ──
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Gap.xl,
                          ),
                          child: Column(
                            children: [
                              SizedBox(
                                height: math.max(
                                  24,
                                  MediaQuery.of(context).size.height * 0.07,
                                ),
                              ),
                              _Logo(
                                asset: brand.logoAsset,
                                intro: _interval(0, 0.5, Curves.elasticOut),
                                breathe: _breathe,
                                pulse: _pulse,
                              ),
                              Gap.h24,
                              _rise(
                                0.15,
                                Text(
                                  brand.appName,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 30,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                  ),
                                ),
                              ),
                              Gap.h8,
                              _rise(
                                0.22,
                                Text(
                                  brand.isBusiness
                                      ? 'The smarter way your business communicates.'
                                      : 'Simple, secure, real conversations.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.75),
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              Gap.h32,
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: Gap.md,
                                runSpacing: Gap.lg,
                                children: [
                                  for (var i = 0; i < features.length; i++)
                                    _FeatureIcon(
                                      feature: features[i],
                                      appear: _interval(
                                        0.3 + i * 0.05,
                                        0.3 + i * 0.05 + 0.3,
                                        Curves.elasticOut,
                                      ),
                                    ),
                                ],
                              ),
                              Gap.h24,
                            ],
                          ),
                        ),
                      ),
                      // ── Bottom: all actions ──
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          Gap.xl,
                          Gap.sm,
                          Gap.xl,
                          math.max(bottomInset, Gap.lg) + Gap.sm,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedSize(
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                              child: _error == null
                                  ? const SizedBox(width: double.infinity)
                                  : Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: Gap.md,
                                      ),
                                      child: Text(
                                        _error!,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Color(0xFFFCA5A5),
                                        ),
                                      ),
                                    ),
                            ),
                            if (selected != null) ...[
                              _rise(
                                0.55,
                                PressScale(
                                  child: _ContinueCard(
                                    number: selected,
                                    brand: brand,
                                    sending: _sending,
                                    onTap: _continue,
                                  ),
                                ),
                              ),
                              if (_known.length > 1)
                                _rise(
                                  0.6,
                                  TextButton(
                                    onPressed: _sending ? null : _chooseSaved,
                                    style: TextButton.styleFrom(
                                      foregroundColor: Colors.white,
                                    ),
                                    child: Text(
                                      'Choose another saved number (${_known.length})',
                                    ),
                                  ),
                                )
                              else
                                Gap.h12,
                            ],
                            _rise(
                              0.65,
                              PressScale(
                                child: selected != null
                                    ? OutlinedButton.icon(
                                        onPressed: _sending
                                            ? null
                                            : () => context.push(
                                                '${Routes.signIn}?new=1',
                                              ),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(
                                            color: Colors.white38,
                                          ),
                                        ),
                                        icon: const Icon(Icons.swap_horiz),
                                        label: const Text(
                                          'Use different contact',
                                        ),
                                      )
                                    : FilledButton.icon(
                                        onPressed: () => context.push(
                                          '${Routes.signIn}?new=1',
                                        ),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: Colors.white,
                                          foregroundColor: brand.primary,
                                        ),
                                        icon: const Icon(Icons.phone_iphone),
                                        label: const Text(
                                          'Sign in / Create account',
                                        ),
                                      ),
                              ),
                            ),
                            Gap.h12,
                            _rise(
                              0.68,
                              TextButton.icon(
                                onPressed: _sending
                                    ? null
                                    : () => context.push(Routes.linkThisDevice),
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(Icons.qr_code_2_rounded),
                                label: const Text('Link as Companion Device'),
                              ),
                            ),
                            _rise(
                              0.7,
                              Text(
                                'We send a one-time code by SMS to verify your number.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.55),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.number,
    required this.brand,
    required this.sending,
    required this.onTap,
  });

  final String number;
  final BrandConfig brand;
  final bool sending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(Radii.lg),
    elevation: 8,
    shadowColor: Colors.black45,
    child: InkWell(
      borderRadius: BorderRadius.circular(Radii.lg),
      onTap: sending ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.md,
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: brand.primary,
              child: const Icon(Icons.phone_iphone, color: Colors.white),
            ),
            Gap.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Continue with this number',
                    style: TextStyle(
                      color: brand.primary.withValues(alpha: 0.7),
                      fontSize: 13,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: SizeTransition(
                        sizeFactor: a,
                        alignment: Alignment.topLeft,
                        child: c,
                      ),
                    ),
                    child: Text(
                      prettyPhone(number),
                      key: ValueKey(number),
                      style: TextStyle(
                        color: brand.primary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: sending
                  ? SizedBox(
                      key: const ValueKey('busy'),
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator.adaptive(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          brand.primary,
                        ),
                      ),
                    )
                  : Icon(
                      Icons.arrow_forward_rounded,
                      key: const ValueKey('go'),
                      color: brand.accent,
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// App icon that springs in, breathes, and sends out pulse rings (RN PulseRing).
class _Logo extends StatelessWidget {
  const _Logo({
    required this.asset,
    required this.intro,
    required this.breathe,
    required this.pulse,
  });

  final String asset;
  final Animation<double> intro;
  final Animation<double> breathe;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    const size = 112.0;
    return SizedBox(
      width: size * 2.2,
      height: size * 1.6,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final offset in const [0.0, 0.5])
            AnimatedBuilder(
              animation: pulse,
              builder: (_, _) {
                final t = (pulse.value + offset) % 1;
                return Opacity(
                  opacity: (t < 0.15 ? t / 0.15 : 1 - t) * 0.6,
                  child: Transform.scale(
                    scale: 1 + t * 1.1,
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.55),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ScaleTransition(
            scale: Tween(begin: 0.5, end: 1.0).animate(intro),
            child: AnimatedBuilder(
              animation: breathe,
              builder: (_, child) => Transform.scale(
                scale: 1 + 0.035 * Curves.easeInOut.transform(breathe.value),
                child: child,
              ),
              child: Hero(
                tag: 'brand-logo',
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x663E92CC),
                        blurRadius: 40,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(30),
                    child: Image.asset(
                      asset,
                      width: size,
                      height: size,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureIcon extends StatelessWidget {
  const _FeatureIcon({required this.feature, required this.appear});

  final _Feature feature;
  final Animation<double> appear;

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: appear,
    child: FadeTransition(
      // appear overshoots past 1 (the scale "pop"); Interval only accepts 0–1.
      // chain() runs its argument first: clamp, then the interval.
      opacity: appear.drive(
        CurveTween(curve: const Interval(0, 0.4)).chain(_Clamp01Tween()),
      ),
      child: SizedBox(
        width: 64,
        child: Column(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    feature.color.withValues(alpha: 0.28),
                    feature.color.withValues(alpha: 0.1),
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
              ),
              child: Icon(feature.icon, color: feature.color, size: 23),
            ),
            Gap.h4,
            Text(
              feature.label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.75),
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Clamps an animation value into 0–1 (for curves that overshoot).
class _Clamp01Tween extends Animatable<double> {
  @override
  double transform(double t) => t.clamp(0.0, 1.0);
}
