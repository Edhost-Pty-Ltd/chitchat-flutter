import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Drag that starts the moment the finger touches (no long press, no wait
/// for the touch slop) and wins over the screen's own gestures (tap to show
/// controls, swipe down to minimise). A touch that hardly moves is a tap.
class ImmediateDrag extends StatelessWidget {
  const ImmediateDrag({super.key, required this.onUpdate, required this.onEnd, this.onTap, required this.child});
  final ValueChanged<Offset> onUpdate;
  final ValueChanged<Velocity> onEnd;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        ImmediateMultiDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<ImmediateMultiDragGestureRecognizer>(
          ImmediateMultiDragGestureRecognizer.new,
          (r) => r.onStart = (_) => _Drag(this),
        ),
      },
      child: child,
    );
  }
}

class _Drag extends Drag {
  _Drag(this.w);
  final ImmediateDrag w;
  double _moved = 0;

  @override
  void update(DragUpdateDetails details) {
    _moved += details.delta.distance;
    w.onUpdate(details.delta);
  }

  @override
  void end(DragEndDetails details) {
    if (_moved < 6 && w.onTap != null) {
      w.onTap!();
    } else {
      w.onEnd(details.velocity);
    }
  }

  @override
  void cancel() => w.onEnd(Velocity.zero);
}
