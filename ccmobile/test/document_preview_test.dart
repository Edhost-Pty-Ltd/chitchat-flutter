import 'dart:io';

import 'package:chitchat/features/chats/screens/document_preview_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late File doc;
  setUp(() {
    doc = File('${Directory.systemTemp.createTempSync('ccdoc').path}/Quote 2026.docx')..writeAsStringSync('x' * 2048);
  });

  Future<Object?> open(WidgetTester tester, {required Future<void> Function() act}) async {
    Object? result = 'not closed';
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showDocumentPreview(
            context,
            documents: [DocumentToSend(file: doc, name: 'Quote 2026.docx')],
            recipient: 'Naledi',
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await act();
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('shows the document and sends the caption', (tester) async {
    final result = await open(tester, act: () async {
      expect(find.text('Quote 2026.docx'), findsWidgets);
      expect(find.text('DOCX · 2.0 KB'), findsOneWidget);
      expect(find.text('To Naledi'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  Signed copy  ');
      await tester.tap(find.byTooltip('Send'));
    });
    expect(result, 'Signed copy');
  });

  testWidgets('closing sends nothing', (tester) async {
    final result = await open(tester, act: () => tester.tap(find.byTooltip('Close')));
    expect(result, isNull);
  });

  test('PDFs are recognised by name or type', () {
    expect(DocumentToSend(file: File('/tmp/a.PDF'), name: 'a.PDF').isPdf, isTrue);
    expect(DocumentToSend(file: File('/tmp/a.docx'), name: 'a.docx').isPdf, isFalse);
  });

  test('spots encrypted PDFs by their /Encrypt entry', () {
    final plain = '%PDF-1.7\n1 0 obj << /Type /Catalog >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF'.codeUnits;
    final locked = '%PDF-1.7\n1 0 obj << /Type /Catalog >> endobj\ntrailer << /Root 1 0 R /Encrypt 5 0 R >>\n%%EOF'.codeUnits;
    expect(pdfIsEncrypted(plain), isFalse);
    expect(pdfIsEncrypted(locked), isTrue);
  });
}
