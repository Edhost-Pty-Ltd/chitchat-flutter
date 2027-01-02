import 'package:chitchat/core/widgets/keyboard_swipe_dismiss.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a swipe down with the keyboard up takes focus away', (t) async {
    final focus = FocusNode();
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(400, 800), viewInsets: EdgeInsets.only(bottom: 300)),
        child: KeyboardSwipeDismiss(
          child: Scaffold(
            body: Column(children: [
              const Expanded(child: ColoredBox(color: Colors.white)),
              TextField(focusNode: focus),
            ]),
          ),
        ),
      ),
    ));
    focus.requestFocus();
    await t.pump();
    expect(focus.hasFocus, isTrue);
    // A short tap does nothing.
    await t.tapAt(const Offset(200, 200));
    await t.pump();
    expect(focus.hasFocus, isTrue);
    await t.dragFrom(const Offset(200, 150), const Offset(0, 120));
    await t.pump();
    expect(focus.hasFocus, isFalse);
  });
}
