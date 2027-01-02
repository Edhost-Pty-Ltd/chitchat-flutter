import 'package:chitchat/features/chats/widgets/phone_link.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> found(String text) => [for (final p in splitPhones(text)) if (p.e164 != null) p.e164!];

void main() {
  test('finds phone numbers the way people type them', () {
    expect(found('Call me on 082 123 4567 later'), ['+27821234567']);
    expect(found('+27 82 123 4567'), ['+27821234567']);
    expect(found('my cell: 0821234567.'), ['+27821234567']);
    expect(found('office (011) 555-1234'), ['+27115551234']);
    expect(found('082-123-4567 or 083 555 0000'), ['+27821234567', '+27835550000']);
  });

  test('leaves amounts, dates, times, links and IDs alone', () {
    expect(found('Pay R1 000 000 today'), isEmpty);
    expect(found('Due 2026-12-24 at 08:30'), isEmpty);
    expect(found('https://example.com/0821234567'), isEmpty);
    expect(found('mail 0821234567@example.com'), isEmpty);
    expect(found('ID 9001015009087'), isEmpty);
    expect(found('code 0000'), isEmpty);
  });

  test('keeps the text around a number', () {
    final parts = splitPhones('Hi, 082 123 4567 is mine');
    expect(parts.map((p) => p.text).join(), 'Hi, 082 123 4567 is mine');
    expect(parts.where((p) => p.e164 != null).single.text, '082 123 4567');
  });
}
