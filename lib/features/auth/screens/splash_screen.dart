import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/errors/app_exception.dart';
import '../providers/session.dart';
import '../providers/session_actions.dart';

/// Shown while the session restores. The router leaves it as soon as the
/// auth state is known.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});
  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final session = ref.watch(sessionProvider);
    final scale = CurvedAnimation(parent: _c, curve: Curves.easeOutBack);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
      backgroundColor: brand.primary,
      body: Center(
        child: FadeTransition(
          opacity: _c,
          child: ScaleTransition(
            scale: Tween(begin: 0.8, end: 1.0).animate(scale),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Image.asset(brand.logoAsset, width: 112, height: 112, fit: BoxFit.cover),
                ),
                const SizedBox(height: 24),
                Text(brand.appName, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700)),
                const SizedBox(height: 48),
                if (session is SessionError) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      "We couldn't load your account. ${AppException.from(session.error).message}",
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: brand.primary),
                    onPressed: () => ref.invalidate(myProfileProvider),
                    child: const Text('Try again'),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: Colors.white70),
                    onPressed: () => ref.read(sessionActionsProvider).signOut(),
                    child: const Text('Sign out'),
                  ),
                ] else
                  const SizedBox(width: 22, height: 22, child: CircularProgressIndicator.adaptive(strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(Colors.white70))),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }
}
