// Desktop smoke test (Windows CI and macOS): the real app starts, Firebase
// initialises, and a Cloud Function call reaches the server. On Windows
// callables go over HTTPS (core/firebase/callable_http.dart).
//   Signed out (fresh install, CI): the QR sign-in screen gets its link
//     request from createDeviceLink and shows the QR code.
//   Signed in (a linked computer): the home screen shows and a signed-in
//     callable is answered by the server.
//
//   flutter test integration_test/desktop_smoke_test.dart -d windows
//   flutter test integration_test/desktop_smoke_test.dart -d macos --dart-define=CALLABLES_OVER_HTTP=true
import 'package:chitchat/core/errors/app_exception.dart';
import 'package:chitchat/core/firebase/functions_api.dart';
import 'package:chitchat/main_messenger.dart' as app;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

Future<Finder?> pumpUntilAny(WidgetTester tester, List<Finder> finders, {Duration timeout = const Duration(seconds: 90)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 250));
    for (final f in finders) {
      if (f.evaluate().isNotEmpty) return f;
    }
  }
  return null;
}

String visibleTexts(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .where((t) => t.trim().isNotEmpty)
    .take(40)
    .join(' | ');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('starts, and a Cloud Function call reaches the server', (tester) async {
    // ignore: avoid_print
    print('SMOKE callables over HTTPS: $callablesOverHttp');
    app.main();
    final welcome = find.text('Continue');
    final home = find.text('Chats');
    final first = await pumpUntilAny(tester, [welcome, home]);
    expect(first, isNotNull, reason: 'Neither the welcome nor the home screen appeared. On screen: ${visibleTexts(tester)}');

    if (first == welcome) {
      await tester.tap(welcome);
      final qr = await pumpUntilAny(tester, [find.byType(QrImageView)]);
      expect(qr, isNotNull, reason: 'No QR code (createDeviceLink failed?). On screen: ${visibleTexts(tester)}');
      // ignore: avoid_print
      print('SMOKE OK: signed out, QR sign-in code from createDeviceLink shown');
      return;
    }

    // Signed in: ask the server about a meeting that does not exist. "not-found"
    // means the call arrived signed in and the server answered.
    final container = ProviderScope.containerOf(tester.element(home.first));
    Object? error;
    try {
      await container.read(functionsApiProvider).createMeetingSignInLink('smoke-test-no-such-meeting');
    } catch (e) {
      error = e;
    }
    expect(error, isA<AppException>().having((e) => e.code, 'code', anyOf('not-found', 'permission-denied')),
        reason: 'Unexpected callable result: $error');
    // ignore: avoid_print
    print('SMOKE OK: signed in, home shown, server answered: ${(error as AppException).code} (${error.message})');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
