import 'package:chitchat/features/calls/services/native_call_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phone numbers go to iOS as numbers, so Recents shows the contact', () {
    expect(CallKitHandle.typeOf('+27821234567'), 'number');
    expect(CallKitHandle.typeOf('+27 82 123 4567'), 'number');
    expect(CallKitHandle.valueOf('+27 82 123 4567'), '+27821234567');
  });
  test('names stay generic and unchanged', () {
    expect(CallKitHandle.typeOf('Naledi M.'), 'generic');
    expect(CallKitHandle.valueOf('Naledi M.'), 'Naledi M.');
    expect(CallKitHandle.typeOf('0821234567'), 'generic');
  });
}
