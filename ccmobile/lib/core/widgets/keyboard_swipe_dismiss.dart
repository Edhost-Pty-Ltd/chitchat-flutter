import 'package:material_ui/material_ui.dart';

/// Everywhere in the app: with the keyboard up, a downward swipe closes it
/// (iOS-style "swipe down to dismiss"), whatever the screen.
///
/// A [Listener] only watches the pointer, so lists still scroll and buttons
/// still work. Swipes that start on the focused text field are left alone
/// (selecting text, moving the cursor).
class KeyboardSwipeDismiss extends StatefulWidget {
  const KeyboardSwipeDismiss({super.key, required this.child});
  final Widget child;

  @override
  State<KeyboardSwipeDismiss> createState() => _KeyboardSwipeDismissState();
}

class _KeyboardSwipeDismissState extends State<KeyboardSwipeDismiss> {
  static const _distance = 44.0;
  Offset? _start;
  int? _pointer;

  bool _onFocusedField(Offset at) {
    final box = FocusManager.instance.primaryFocus?.context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    return (box.localToGlobal(Offset.zero) & box.size).contains(at);
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          if (_pointer != null) return; // one finger only
          if (MediaQuery.viewInsetsOf(context).bottom <= 0 || _onFocusedField(e.position)) return;
          _pointer = e.pointer;
          _start = e.position;
        },
        onPointerMove: (e) {
          final start = _start;
          if (e.pointer != _pointer || start == null) return;
          final d = e.position - start;
          if (d.dy > _distance && d.dy > d.dx.abs() * 1.4) {
            FocusManager.instance.primaryFocus?.unfocus();
            _start = null;
          }
        },
        onPointerUp: (e) {
          if (e.pointer == _pointer) {
            _pointer = null;
            _start = null;
          }
        },
        onPointerCancel: (e) {
          if (e.pointer == _pointer) {
            _pointer = null;
            _start = null;
          }
        },
        child: widget.child,
      );
}
