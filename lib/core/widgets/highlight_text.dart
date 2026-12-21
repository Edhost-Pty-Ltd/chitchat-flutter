import 'package:material_ui/material_ui.dart';

/// [text] with every match of [query] (any case) in [match] style, for
/// search results. No query: the text as it is.
List<TextSpan> highlightSpans(String text, String query, {required TextStyle match}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [TextSpan(text: text)];
  final lower = text.toLowerCase();
  final spans = <TextSpan>[];
  var start = 0;
  while (true) {
    final i = lower.indexOf(q, start);
    if (i < 0) break;
    if (i > start) spans.add(TextSpan(text: text.substring(start, i)));
    spans.add(TextSpan(text: text.substring(i, i + q.length), style: match));
    start = i + q.length;
  }
  if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
  return spans;
}

/// One line of text with the search match in bold.
class HighlightText extends StatelessWidget {
  const HighlightText(this.text, {super.key, required this.query, this.style, this.matchStyle, this.maxLines = 1});
  final String text;
  final String query;
  final TextStyle? style;
  /// Default: bold in the theme's primary colour.
  final TextStyle? matchStyle;
  final int maxLines;
  @override
  Widget build(BuildContext context) {
    final match = matchStyle ??
        TextStyle(fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.primary);
    return Text.rich(
      TextSpan(children: highlightSpans(text, query, match: match)),
      style: style,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
