import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    final pinEnabled =
        await ref.read(securityRepositoryProvider).isPinEnabled();
    if (!pinEnabled || !mounted) return;
    setState(() => _locked = true);
    await _showPinEntry();
  }

  Future<void> _showPinEntry() async {
    if (!mounted) return;
    await Navigator.of(context, rootNavigator: true).push<bool>(
      PageRouteBuilder<bool>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => const PinEntryScreen(),
        transitionsBuilder: (_, anim, __, child) => FadeTransition(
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
