import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/brand_config.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/theme/app_spacing.dart';
import '../widgets/brand_backdrop.dart';
import 'legal_text.dart';

/// First screen: the Terms & Conditions, which must be accepted before
/// sign-in (RN WelcomeScreen). The buttons stay pinned at the bottom.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();
  final _scroll = ScrollController();
  bool _readToEnd = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (!_readToEnd &&
          _scroll.hasClients &&
          _scroll.position.extentAfter < 24) {
        setState(() => _readToEnd = true);
      }
    });
    // Short terms on a tall screen: nothing to scroll.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _scroll.hasClients &&
          _scroll.position.maxScrollExtent < 24) {
        setState(() => _readToEnd = true);
      }
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _rise(double from, Widget child) {
    final a = CurvedAnimation(
      parent: _intro,
      curve: Interval(
        from,
        (from + 0.4).clamp(0.0, 1.0),
        curve: Curves.easeOutCubic,
      ),
    );
    return FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.12),
          end: Offset.zero,
        ).animate(a),
        child: child,
      ),
    );
  }

  Future<void> _agree() async {
    HapticFeedback.mediumImpact();
    setState(() => _leaving = true);
    await ref.read(localPrefsProvider).acceptTerms(BrandConfig.termsVersion);
    ref.read(termsAcceptedProvider.notifier).accept();
    if (mounted) context.go(Routes.start);
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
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
              child: Column(
                children: [
                  Gap.h16,
                  _rise(
                    0,
                    ScaleTransition(
                      scale: Tween(begin: 0.6, end: 1.0).animate(
                        CurvedAnimation(
                          parent: _intro,
                          curve: const Interval(
                            0,
                            0.55,
                            curve: Curves.elasticOut,
                          ),
                        ),
                      ),
                      child: Hero(
                        tag: 'brand-logo',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(22),
                          child: Image.asset(
                            brand.logoAsset,
                            width: 76,
                            height: 76,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Gap.h12,
                  _rise(
                    0.1,
                    Text(
                      'Welcome to ${brand.appName}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  Gap.h4,
                  _rise(
                    0.16,
                    Text(
                      'Please read and accept our Terms & Conditions',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.75),
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Gap.h16,
                  // The terms, on frosted glass that follows light or dark mode.
                  Expanded(
                    child: _rise(
                      0.24,
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(Radii.xl),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color:
                                    (dark
                                            ? const Color(0xFF0B1220)
                                            : Colors.white)
                                        .withValues(alpha: dark ? 0.72 : 0.92),
                                borderRadius: BorderRadius.circular(Radii.xl),
                                border: Border.all(
                                  color: Colors.white.withValues(
                                    alpha: dark ? 0.12 : 0.6,
                                  ),
                                ),
                              ),
                              child: _TermsBody(
                                scroll: _scroll,
                                appName: brand.appName,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Pinned actions.
                  _rise(
                    0.4,
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        Gap.lg,
                        Gap.md,
                        Gap.lg,
                        math.max(bottomInset, Gap.md) + Gap.sm,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedOpacity(
                            duration: const Duration(milliseconds: 300),
                            opacity: _readToEnd ? 0 : 1,
                            child: Text(
                              'Scroll to read all the terms',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Gap.h8,
                          PressScale(
                            child: FilledButton(
                              onPressed: _leaving ? null : _agree,
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: brand.primary,
                                disabledBackgroundColor: Colors.white70,
                              ),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                child: _leaving
                                    ? SizedBox(
                                        key: const ValueKey('busy'),
                                        width: 20,
                                        height: 20,
                                        child:
                                            CircularProgressIndicator.adaptive(
                                              strokeWidth: 2,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                    brand.primary,
                                                  ),
                                            ),
                                      )
                                    : const Text(
                                        'Agree and continue',
                                        key: ValueKey('label'),
                                      ),
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => launchUrl(
                              Uri.parse(brand.privacyUrl),
                              mode: LaunchMode.inAppBrowserView,
                            ),
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            child: const Text('Read the Privacy Policy'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TermsBody extends StatelessWidget {
  const _TermsBody({required this.scroll, required this.appName});

  final ScrollController scroll;
  final String appName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scrollbar(
      controller: scroll,
      child: ListView(
        controller: scroll,
        padding: const EdgeInsets.all(Gap.xl),
        children: [
          Text('Terms & Conditions', style: theme.textTheme.titleLarge),
          Gap.h4,
          Text(
            'Last updated: November 2026',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Gap.h16,
          for (final (title, body) in termsSections(appName)) ...[
            Text(title, style: theme.textTheme.titleMedium),
            Gap.h4,
            Text(body, style: theme.textTheme.bodyMedium),
            Gap.h16,
          ],
        ],
      ),
    );
  }
}

/// Max-width wrapper used by the auth screens.
class ContentPadding extends StatelessWidget {
  const ContentPadding({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
        child: child,
      ),
    ),
  );
}

/// Accepted-terms state, seeded from LocalPrefs in bootstrap.
final termsAcceptedProvider = NotifierProvider<TermsAcceptedNotifier, bool>(
  TermsAcceptedNotifier.new,
);

class TermsAcceptedNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.read(localPrefsProvider).acceptedTermsVersion ==
      BrandConfig.termsVersion;
  void accept() => state = true;
}
