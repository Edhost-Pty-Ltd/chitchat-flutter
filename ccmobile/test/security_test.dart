import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:chitchat/features/security/data/account_security.dart';
import 'package:chitchat/features/security/screens/account_recovery_screen.dart';
import 'package:chitchat/features/security/widgets/security_widgets.dart';
import 'package:chitchat/features/settings/data/data_export.dart';
import 'package:chitchat/features/settings/screens/data_permissions_screen.dart';
import 'package:chitchat/features/settings/screens/encryption_screen.dart';
import 'package:chitchat/features/safety/link_safety.dart';
import 'package:chitchat/features/profile/data/profile_repository.dart';
import 'package:chitchat/features/profile/domain/user_profile.dart';

SecurityEvent ev(String id, {bool alert = true, bool resolved = false, String? device, Duration age = Duration.zero}) => SecurityEvent(
      id: id,
      type: 'newSignIn',
      title: 'New sign-in on iPhone 15',
      at: DateTime.now().subtract(age),
      alert: alert,
      resolved: resolved,
      deviceId: device,
    );

void main() {
  group('security alerts', () {
    test('shows the newest open alert about another device', () {
      expect(openAlert([ev('a', device: 'me'), ev('b', device: 'other')], thisDeviceId: 'me')?.id, 'b');
    });
    test('ignores resolved, old and non-alert events', () {
      expect(openAlert([ev('a', resolved: true), ev('b', alert: false), ev('c', age: const Duration(days: 9))]), isNull);
    });
    test('headline adds the place when known', () {
      final e = SecurityEvent(id: 'x', type: 'newSignIn', title: 'New sign-in on iPhone 15', at: DateTime.now(), place: 'Johannesburg');
      expect(e.headline, 'New sign-in on iPhone 15 · Johannesburg');
    });
  });

  test('recovery email check', () {
    expect(looksLikeEmail('a@b.co'), isTrue);
    expect(looksLikeEmail('a@b'), isFalse);
    expect(looksLikeEmail('not an email'), isFalse);
  });

  test('who can message me is part of the privacy settings', () {
    final p = PrivacySettings.fromMap({'messages': 'Contacts'});
    expect(p.messages, PrivacyLevel.contacts);
    expect(p.toMap()['messages'], 'Contacts');
    expect(const PrivacySettings().messages, PrivacyLevel.everyone);
    expect(p.copyWith(messages: PrivacyLevel.nobody).messages, PrivacyLevel.nobody);
  });

  test('data export writes plain JSON with ISO dates', () {
    final text = encodeExport({
      'profile': {'displayName': 'Thandi', 'when': DateTime.utc(2026, 1, 2)},
    }, now: DateTime.utc(2026, 5, 1));
    expect(text, contains('"displayName": "Thandi"'));
    expect(text, contains('2026-01-02T00:00:00.000Z'));
    expect(text, contains('"exportedAt": "2026-05-01T00:00:00.000Z"'));
  });

  test('permission labels', () {
    expect(kPermissionInfos.map((p) => p.id), containsAll(['camera', 'mic', 'photos', 'contacts', 'location', 'notifications', 'faceid']));
  });

  testWidgets('the encryption page is honest about end-to-end encryption', (tester) async {
    tester.view.physicalSize = const Size(900, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: EncryptionScreen()));
    final texts = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data ?? '').join('\n');
    expect(texts, contains('does not use end-to-end encryption yet'));
    expect(texts, contains('72 hours'));
    expect(texts, contains('DTLS-SRTP'));
    expect(texts, contains('staff'));
    expect(texts, isNot(contains('End-to-end encrypted')));
  });

  testWidgets('the link warning sheet shows the real host and both choices', (tester) async {
    final verdict = assessLink('https://bit.ly/abc');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LinkWarningSheet(verdict: verdict))));
    expect(find.text('bit.ly'), findsOneWidget);
    expect(find.text('Open anyway'), findsOneWidget);
    expect(find.text('Go back'), findsOneWidget);
  });

  testWidgets('the PIN page rejects a wrong PIN with the message and accepts a right one', (tester) async {
    String? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => result = await askPin(c, title: 'Enter your PIN', subtitle: 's', onSubmit: (pin) async => pin == '123456' ? null : 'Wrong PIN'),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your PIN'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '000000');
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(find.text('Wrong PIN'), findsOneWidget);
    expect(result, isNull);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(result, '123456');
  });
}
