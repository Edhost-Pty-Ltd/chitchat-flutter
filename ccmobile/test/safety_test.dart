import 'package:flutter_test/flutter_test.dart';
import 'package:chitchat/features/safety/link_safety.dart';
import 'package:chitchat/features/safety/scam_signals.dart';

void main() {
  group('link safety', () {
    test('a normal https link is fine', () {
      expect(assessLink('https://www.fnb.co.za/login').suspicious, isFalse);
      expect(assessLink('https://example.com/a?b=1').suspicious, isFalse);
    });
    test('flags punycode and non-ASCII hosts', () {
      expect(assessLink('https://xn--pple-43d.com').suspicious, isTrue);
      expect(assessLink('https://аpple.com').suspicious, isTrue); // Cyrillic a
    });
    test('flags shorteners, IP addresses, risky TLDs, plain http and @ tricks', () {
      expect(assessLink('https://bit.ly/3abc').reasons.single, contains('shortened'));
      expect(assessLink('https://192.168.4.7/pay').reasons.single, contains('number address'));
      expect(assessLink('https://win-prize.xyz').suspicious, isTrue);
      expect(assessLink('http://example.com').reasons.single, contains('not secure'));
      expect(assessLink('https://mybank.com@evil.example.org/x').reasons.join(), contains('@'));
    });
    test('flags display text that names another site', () {
      final v = assessLink('https://evil.example.org/x', displayText: 'www.mybank.co.za');
      expect(v.suspicious, isTrue);
      expect(v.reasons.join(), contains('www.mybank.co.za'));
      expect(assessLink('https://www.mybank.co.za/a', displayText: 'mybank.co.za').suspicious, isFalse);
    });
    test('mybank.com.evil.xyz is not mybank.com', () {
      expect(registrableDomain('mybank.com.evil.xyz'), 'evil.xyz');
      expect(registrableDomain('pay.shop.co.za'), 'shop.co.za');
    });
    test('finds risky links in message text', () {
      expect(suspiciousLinksIn('see https://bit.ly/x and https://example.com').length, 1);
      expect(suspiciousLinksIn('no links here'), isEmpty);
      expect(suspiciousLinksIn(null), isEmpty);
    });
  });

  group('money and scam wording', () {
    test('catches money asks', () {
      for (final t in ['Please send money now', 'EFT to this account number 1234', 'give me the OTP', 'buy a gift card', 'Pay R500 today', 'my banking details']) {
        expect(mentionsMoney(t), isTrue, reason: t);
      }
    });
    test('leaves ordinary chat alone', () {
      for (final t in ['See you at 5', 'Happy birthday!', 'Send me the photo', 'Rooms are 5 and 6']) {
        expect(mentionsMoney(t), isFalse, reason: t);
      }
    });
  });

  group('lookalike names', () {
    test('close to a saved contact', () {
      expect(lookalikeOf('Thandi Mokoena', ['Thandi Mokoenaa', 'Sipho']), 'Thandi Mokoenaa');
      expect(lookalikeOf('Th4ndi M0koena', ['Thandi Mokoena']), 'Thandi Mokoena');
    });
    test('not the same name, not a different person', () {
      expect(lookalikeOf('Thandi Mokoena', ['Thandi Mokoena']), isNull);
      expect(lookalikeOf('Peter Smith', ['Thandi Mokoena']), isNull);
      expect(lookalikeOf('Al', ['Alan']), isNull);
    });
    test('levenshtein', () {
      expect(levenshtein('kitten', 'sitting'), 3);
      expect(levenshtein('', 'abc'), 3);
    });
  });

  group('chat assessment', () {
    test('first-time payment request from a stranger warns', () {
      final a = assessChat(
        isContact: false,
        hasHistory: false,
        otherName: 'Stranger',
        savedNames: const [],
        incoming: [(text: null, paymentRequest: true)],
      );
      expect(a.firstTimeMoneyAsk, isTrue);
    });
    test('does not warn when it is a contact or I wrote first', () {
      for (final (contact, history) in [(true, false), (false, true)]) {
        final a = assessChat(isContact: contact, hasHistory: history, otherName: 'X', savedNames: const [], incoming: [(text: 'send money', paymentRequest: false)]);
        expect(a.firstTimeMoneyAsk, isFalse);
      }
    });
    test('an unknown sender copying a contact name is flagged', () {
      final a = assessChat(isContact: false, hasHistory: false, otherName: 'Mum Jane', savedNames: const ['Mum  Jane'], incoming: const []);
      // Same name apart from spacing counts as a copy.
      expect(a.lookalikeOf, isNotNull);
      expect(a.any, isTrue);
    });
  });
}
