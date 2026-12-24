/// Group invite links, the same shape the live RN apps share
/// (utils/groupInvite.ts), so links already in people's chats stay valid.
const kInviteHost = 'https://chitchat.app/join/';

String inviteLink(String code) => '$kInviteHost$code';

String inviteShareMessage(String? groupName, String code) {
  final name = groupName?.trim().isNotEmpty == true ? '"${groupName!.trim()}"' : 'my group';
  return 'Join $name on ChitChat: ${inviteLink(code)}';
}

/// The invite code in a pasted link (`https://chitchat.app/join/<code>`,
/// `chitchat://join/<code>`) or a bare code; null if it is neither.
String? inviteCodeFrom(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final m = RegExp(r'^(?:https?://(?:www\.)?chitchat\.app|chitchat://)/?join/([^/?#\s]+)/?(?:[?#].*)?$', caseSensitive: false).firstMatch(text);
  final candidate = m?.group(1) ?? text;
  return RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(candidate) ? candidate : null;
}
