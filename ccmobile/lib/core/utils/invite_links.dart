/// Group invite links: https://mychitchat.co.za/join/<code>. The website
/// hands them to the app when it is installed (iOS universal links, Android
/// app links: ccweb/apps/website/public/.well-known) and otherwise shows a
/// page to open or get ChitChat. Older chitchat.app links still parse.
const kInviteHost = 'https://mychitchat.co.za/join/';

String inviteLink(String code) => '$kInviteHost$code';

String inviteShareMessage(String? groupName, String code) {
  final name = groupName?.trim().isNotEmpty == true ? '"${groupName!.trim()}"' : 'my group';
  return 'Join $name on ChitChat: ${inviteLink(code)}';
}

/// The invite code in a pasted link (`https://mychitchat.co.za/join/<code>`,
/// the older `https://chitchat.app/join/<code>`,
/// `chitchat://join/<code>`) or a bare code; null if it is neither.
String? inviteCodeFrom(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final m = RegExp(r'^(?:https?://(?:www\.)?(?:mychitchat\.co\.za|chitchat\.app)|chitchat://)/?join/([^/?#\s]+)/?(?:[?#].*)?$', caseSensitive: false).firstMatch(text);
  final candidate = m?.group(1) ?? text;
  return RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(candidate) ? candidate : null;
}
