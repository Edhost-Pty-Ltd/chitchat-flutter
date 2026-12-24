/// Something to show in the in-app banner (InAppBanner) while the app is
/// open: a new message or reaction from the live chat list, or a push that
/// is not about a chat (status reactions).
class InAppNotice {
  const InAppNotice({
    required this.type,
    required this.title,
    required this.body,
    this.chatId,
    this.photoPath,
    this.isGroup = false,
  });

  /// From a push's data (same fields on Android and iOS,
  /// functions/src/messages/messages.service.ts). Null when there is nothing
  /// to show.
  static InAppNotice? fromData(
    Map<String, dynamic> data, {
    String? title,
    String? body,
  }) {
    String? s(String k) {
      final v = data[k];
      return v is String && v.isNotEmpty ? v : null;
    }

    final t = s('title') ?? title;
    final b = s('body') ?? body;
    if (t == null && b == null) return null;
    return InAppNotice(
      type: s('type') ?? '',
      title: t ?? '',
      body: b ?? '',
      chatId: s('chatId'),
      photoPath: s('senderPhotoPath'),
      isGroup: data['isGroup'] == 'true' || data['isGroup'] == true,
    );
  }

  final String type;
  final String title;
  final String body;
  final String? chatId;
  final String? photoPath;
  final bool isGroup;

  /// Messages and reactions belong to a chat: they open it and can be
  /// previewed and answered from the banner.
  bool get isChat =>
      chatId != null && (type == 'message' || type == 'reaction');
}
