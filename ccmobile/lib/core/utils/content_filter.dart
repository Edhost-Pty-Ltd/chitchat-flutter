/// Basic word screening for user text (Apple guideline 1.2).
/// Same list and word-boundary rule as react-native/src/utils/contentFilter.ts:
/// "kill" is masked, "skill" is not.
const _words = [
  'abuse', 'hate', 'kill', 'suicide',
  'nigger', 'faggot', 'cunt', 'shit', 'fuck', 'bitch', 'asshole',
  'rape', 'slut', 'whore', 'retard', 'molest',
];

final _regex = RegExp('\\b(${_words.map(RegExp.escape).join('|')})\\b', caseSensitive: false);

({String text, bool flagged}) filterContent(String? input) {
  if (input == null || input.isEmpty) return (text: input ?? '', flagged: false);
  var flagged = false;
  final text = input.replaceAllMapped(_regex, (m) {
    flagged = true;
    return '*' * m.group(0)!.length;
  });
  return (text: text, flagged: flagged);
}
