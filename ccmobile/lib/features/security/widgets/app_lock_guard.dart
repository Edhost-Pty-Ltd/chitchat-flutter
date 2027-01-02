import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/routing/routes.dart' show goRouterProvider;
import '../data/security_repository.dart';
import '../screens/pin_entry_screen.dart';

/// Wraps the entire app and shows the PIN entry screen whenever:
///   • The app is cold-started and PIN is enabled
///   • The app comes back from background after [_lockAfter]
///
/// Usage — wrap [ChitChatApp]'s body:
///   child: AppLockGuard(child: actualContent)
class AppLockGuard extends ConsumerStatefulWidget {
  const AppLockGuard({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AppLockGuard> createState() => _AppLockGuardState();
}

class _AppLockGuardState extends ConsumerState<AppLockGuard>
    with WidgetsBindingObserver {
  /// How long in background before re-locking (matches WhatsApp Business).
  static const _lockAfter = Duration(minutes: 1);

  bool _locked = false;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Check on cold start.
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkLock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
        _backgroundedAt ??= DateTime.now();

      case AppLifecycleState.resumed:
        final bg = _backgroundedAt;
        _backgroundedAt = null;
        if (bg != null) {
          final elapsed = DateTime.now().difference(bg);
          if (elapsed >= _lockAfter) _checkLock();
        }

      default:
        break;
    }
  }

  Future<void> _checkLock() async {
    // Signed out: there is no account to protect, so the app stays usable.
    if (FirebaseAuth.instance.currentUser == null) return;
    final pinEnabled =
        await ref.read(securityRepositoryProvider).isPinEnabled();
    if (!pinEnabled || !mounted) return;
    setState(() => _locked = true);
    await _showPinEntry();
  }

  Future<void> _showPinEntry() async {
    // This widget sits above the app's Navigator (MaterialApp.builder), so the
    // route must be pushed through the router's own navigator. It may not exist
    // yet on a cold start: wait for it, otherwise the lock barrier would stay
    // up with no PIN screen and block every tap.
    NavigatorState? nav;
    for (var i = 0; i < 50 && mounted; i++) {
      nav = ref.read(goRouterProvider).routerDelegate.navigatorKey.currentState;
      if (nav != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted) return;
    if (nav == null) {
      setState(() => _locked = false);
      return;
    }
    await nav.push<bool>(
      PageRouteBuilder<bool>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, _, _) => const PinEntryScreen(),
        transitionsBuilder: (_, anim, _, child) => FadeTransition(
          opacity: anim,
          child: child,
        ),
      ),
    );
    if (mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    // Blur/hide the UI while locked so it's not visible in the app switcher.
    return Stack(
      children: [
        widget.child,
        if (_locked)
          const ModalBarrier(
            color: Colors.transparent,
            dismissible: false,
          ),
      ],
    );
  }
}
