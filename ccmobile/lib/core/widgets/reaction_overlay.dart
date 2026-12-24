import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// One floating reaction shown during a call.
class CallReaction {
  const CallReaction({required this.emoji, this.name});
  final String emoji;
  final String? name;
}

/// Emoji reactions that float up over the call screen, hold for three
/// seconds and fade out. Put it inside a [Stack]; every arrival on [stream]
/// starts its own animation.
class CallReactionOverlay extends StatefulWidget {
  const CallReactionOverlay({super.key, required this.stream});
  final Stream<CallReaction> stream;

  @override
  State<CallReactionOverlay> createState() => _CallReactionOverlayState();
}

class _CallReactionOverlayState extends State<CallReactionOverlay> {
  final _entries = <({Object id, CallReaction reaction})>[];
  StreamSubscription<CallReaction>? _sub;
  int _nextId = 0;

  @override
  void initState() {
    super.initState();
    _sub = widget.stream.listen(_add);
  }

  void _add(CallReaction r) {
    if (!mounted) return;
    setState(() => _entries.add((id: _nextId++, reaction: r)));
  }

  void _remove(Object id) {
    if (!mounted) return;
    setState(() => _entries.removeWhere((e) => e.id == id));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: IgnorePointer(
      child: Stack(
        children: [
          for (final e in _entries)
            _FloatingReaction(
              key: ValueKey(e.id),
              reaction: e.reaction,
              onDone: () => _remove(e.id),
            ),
        ],
      ),
    ),
  );
}

class _FloatingReaction extends StatefulWidget {
  const _FloatingReaction({super.key, required this.reaction, required this.onDone});
  final CallReaction reaction;
  final VoidCallback onDone;

  @override
  State<_FloatingReaction> createState() => _FloatingReactionState();
}

class _FloatingReactionState extends State<_FloatingReaction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  );

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    });
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.reaction.name;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final opacity = t < 0.12
            ? t / 0.12
            : (t > 0.78 ? (1 - t) / 0.22 : 1.0);
        return Align(
          alignment: Alignment(0.25, 0.95 - 1.6 * t),
          child: Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.reaction.emoji,
                  style: TextStyle(
                    fontSize: 38 + 10 * t,
                    shadows: const [
                      Shadow(blurRadius: 10, color: Colors.black54),
                    ],
                  ),
                ),
                if (name != null && name.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      name,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
