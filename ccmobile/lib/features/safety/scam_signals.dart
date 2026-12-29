// Heuristics that warn about scams in a chat. They never block anything.

/// Words and shapes that go with money requests and account takeover.
final _moneyPatterns = <RegExp>[
  RegExp(r'send\s+(me\s+)?(some\s+)?money', caseSensitive: false),
  RegExp(r'\beft\b', caseSensitive: false),
  RegExp(r'\bbank(ing)?\b', caseSensitive: false),
  RegExp(r'account\s*(number|no\.?|#)', caseSensitive: false),
  RegExp(r'\b(otp|one[\s-]?time\s+(pin|password|code))\b', caseSensitive: false),
  RegExp(r'\bpin\b', caseSensitive: false),
  RegExp(r'gift\s*card', caseSensitive: false),
  RegExp(r'\b(voucher|e-?wallet|cash\s*send|bitcoin|crypto|western\s+union)\b', caseSensitive: false),
  RegExp(r'(?<![A-Za-z])R\s?\d[\d\s,.]*\d\b|(?<![A-Za-z])R\s?\d\b'),
  RegExp(r'\b(deposit|transfer)\b.{0,30}\b(now|today|urgent|asap)\b', caseSensitive: false),
];

/// Does [text] mention money or banking details?
bool mentionsMoney(String? text) => text != null && text.isNotEmpty && _moneyPatterns.any((p) => p.hasMatch(text));

/// Lower case, no accents or punctuation, single spaces. "Thandi  M." == "thandi m".
String normaliseName(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[àáâãäå]'), 'a')
    .replaceAll(RegExp(r'[èéêë]'), 'e')
    .replaceAll(RegExp(r'[ìíîï]'), 'i')
    .replaceAll(RegExp(r'[òóôõö]'), 'o')
    .replaceAll(RegExp(r'[ùúûü]'), 'u')
    .replaceAll('0', 'o')
    .replaceAll('1', 'l')
    .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Edit distance between two strings.
int levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = [cur[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
    }
    prev = cur;
  }
  return prev[b.length];
}

/// The saved name that [name] imitates (close but not the same), or null.
/// Short names need an exact-ish match; the allowed distance grows with length.
String? lookalikeOf(String name, Iterable<String> savedNames) {
  final n = normaliseName(name);
  if (n.length < 4) return null;
  String? best;
  var bestDistance = 1 << 30;
  for (final saved in savedNames) {
    final s = normaliseName(saved);
    if (s.length < 4) continue;
    final d = levenshtein(n, s);
    // The same name (distance 0 after cleaning) is also a copy when the text differs ("Thandi M" vs "thandi  m").
    final allowed = s.length >= 12 ? 3 : (s.length >= 7 ? 2 : 1);
    final differsFromSaved = name.trim() != saved.trim();
    if (d <= allowed && differsFromSaved && d < bestDistance) {
      best = saved;
      bestDistance = d;
    }
  }
  return best;
}

/// What the chat should warn about, from the facts the screen already has.
enum ScamWarning { firstTimeMoneyAsk, lookalikeName }

class ScamAssessment {
  const ScamAssessment({this.firstTimeMoneyAsk = false, this.lookalikeOf});
  final bool firstTimeMoneyAsk;

  /// The saved contact or verified business this sender's name imitates.
  final String? lookalikeOf;
  bool get any => firstTimeMoneyAsk || lookalikeOf != null;
}

/// [isContact]: the sender is in my phone book. [hasHistory]: I have sent them a message
/// (a chat I started is not a stranger asking). [incoming] are the other person's texts and
/// whether each is a payment request.
ScamAssessment assessChat({
  required bool isContact,
  required bool hasHistory,
  required String otherName,
  required Iterable<String> savedNames,
  required Iterable<({String? text, bool paymentRequest})> incoming,
}) {
  final unknown = !isContact && !hasHistory;
  final moneyAsk = unknown && incoming.any((m) => m.paymentRequest || mentionsMoney(m.text));
  final look = isContact ? null : lookalikeOf(otherName, savedNames);
  return ScamAssessment(firstTimeMoneyAsk: moneyAsk, lookalikeOf: look);
}
