import 'package:chitchat/core/utils/invite_links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('invite links use the website and parse in every form', () {
    expect(inviteLink('abcDEF12_x'), 'https://mychitchat.co.za/join/abcDEF12_x');
    for (final s in [
      'https://mychitchat.co.za/join/abcDEF12_x',
      'https://www.mychitchat.co.za/join/abcDEF12_x?utm=1',
      'https://chitchat.app/join/abcDEF12_x',
      'chitchat://join/abcDEF12_x',
      'abcDEF12_x',
    ]) {
      expect(inviteCodeFrom(s), 'abcDEF12_x', reason: s);
    }
    expect(inviteCodeFrom('https://evil.example/join/abcDEF12_x'), isNull);
  });
}
