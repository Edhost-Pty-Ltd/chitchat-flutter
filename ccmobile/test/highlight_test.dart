import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:chitchat/core/widgets/highlight_text.dart';

void main() {
  test('every match is bold, any case', () {
    const bold = TextStyle(fontWeight: FontWeight.w800);
    final spans = highlightSpans('Paballo and pabi', 'PAB', match: bold);
    expect(spans.map((s) => s.text), ['Pab', 'allo and ', 'pab', 'i']);
    expect(spans.where((s) => s.style == bold).length, 2);
    expect(highlightSpans('Kgaogelo', '', match: bold).single.text, 'Kgaogelo');
  });
}
