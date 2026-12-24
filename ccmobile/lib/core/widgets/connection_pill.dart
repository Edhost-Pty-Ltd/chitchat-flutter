import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../network/connection_status.dart';

/// Wraps every screen (MaterialApp.builder, inside the call frame): while
/// the app is offline a small "⟳ Connecting..." / "⟳ Waiting for
/// connection" pill floats at the top centre, level with the header
/// buttons (on Chats: between the ⋯ and camera buttons). It stays put while
/// screens scroll and lets taps through to the header under it.
class ConnectionPillOverlay extends StatelessWidget {
  const ConnectionPillOverlay({super.key, required this.child});
  final Widget child;

  /// Header buttons are 44 high with 8 of top padding (TopButtonsBar).
  static const _buttonsCentre = 8 + 44 / 2;
  static const _height = 30.0;

  /// Room left for the header buttons on each side (⋯ on the left; camera
  /// and + on the right).
  static const _sideClearance = 124.0;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    return Stack(children: [
      child,
      Positioned(
        top: top + _buttonsCentre - _height / 2,
        left: _sideClearance,
        right: _sideClearance,
        height: _height,
        child: IgnorePointer(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: (width - 2 * _sideClearance).clamp(120.0, 320.0)),
              child: const _ConnectionPill(),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _ConnectionPill extends ConsumerWidget {
  const _ConnectionPill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(connectionStatusProvider).value ?? ConnectionStatus.online;
    final text = switch (status) {
      ConnectionStatus.online => null,
      ConnectionStatus.connecting => 'Connecting...',
      ConnectionStatus.waitingForNetwork => 'Waiting for connection',
    };
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(position: Tween(begin: const Offset(0, -0.4), end: Offset.zero).animate(anim), child: child),
      ),
      child: text == null
          ? const SizedBox.shrink(key: ValueKey('online'))
          : Semantics(
              key: ValueKey(text),
              liveRegion: true,
              label: text,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: dark ? const Color(0xF22C2C2E) : const Color(0xF2FFFFFF),
                  borderRadius: BorderRadius.circular(15),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 2))],
                ),
                // Shrinks the text on narrow phones rather than overflowing.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(fg.withValues(alpha: 0.75))),
                    ),
                    const SizedBox(width: 7),
                    Text(text, maxLines: 1, style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
    );
  }
}
