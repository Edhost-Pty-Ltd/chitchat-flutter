import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../../../core/utils/firestore_parsing.dart';
import 'chat_models.dart';

/// A message I starred: a private copy kept in users/{uid}/starred, so it
/// stays readable after the server deletes the original (72 hours).
@immutable
class StarredMessage {
  const StarredMessage({
    required this.id,
    required this.chatId,
    required this.senderId,
    required this.type,
    this.text,
    this.fileName,
    this.mimeType,
    this.size,
    this.durationMs,
    this.createdAt,
    this.starredAt,
  });

  /// The message id (also the document id).
  final String id;
  final String chatId;
  final String senderId;
  final MessageType type;
  final String? text;

  /// Media summary: no storage path, the file may be gone by now.
  final String? fileName;
  final String? mimeType;
  final int? size;
  final int? durationMs;
  final DateTime? createdAt;
  final DateTime? starredAt;

  bool get hasMedia => type == MessageType.image || type == MessageType.video || type == MessageType.voice || type == MessageType.file;

  /// What the saved message says, for lists and search.
  String get summary {
    final t = (text ?? '').trim();
    if (t.isNotEmpty) return t;
    return typeLabel;
  }

  /// "Photo", "Video 0:12", "Voice message 0:05", the file name...
  String get typeLabel {
    String clock() {
      final s = ((durationMs ?? 0) / 1000).round();
      return s <= 0 ? '' : ' ${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    }

    return switch (type) {
      MessageType.image => 'Photo',
      MessageType.video => 'Video${clock()}',
      MessageType.voice => 'Voice message${clock()}',
      MessageType.file => fileName ?? 'Document',
      MessageType.location => 'Location',
      MessageType.contact => 'Contact',
      MessageType.poll => 'Poll',
      MessageType.sticker => 'Sticker',
      MessageType.gif => 'GIF',
      MessageType.catalog => 'Product',
      MessageType.order => 'Order',
      MessageType.tasks => 'Task list',
      MessageType.reminder => 'Reminder',
      _ => 'Message',
    };
  }

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return '${text ?? ''} ${fileName ?? ''}'.toLowerCase().contains(q);
  }

  factory StarredMessage.fromMap(String id, Map<String, dynamic> m) {
    final media = readMap(m['media']);
    return StarredMessage(
      id: id,
      chatId: readString(m['chatId']) ?? '',
      senderId: readString(m['senderId']) ?? '',
      type: parseMessageType(m['type']),
      text: readString(m['text']),
      fileName: readString(media['fileName']),
      mimeType: readString(media['mimeType']),
      size: media['size'] is num ? (media['size'] as num).toInt() : null,
      durationMs: media['durationMs'] is num ? (media['durationMs'] as num).toInt() : null,
      createdAt: readTime(m['createdAt']),
      starredAt: readTime(m['starredAt']),
    );
  }

  /// What is written to Firestore when [m] is starred (rules: starred/).
  static Map<String, dynamic> snapshotOf(ChatMessage m) {
    final media = m.media;
    final text = m.text;
    return {
      'chatId': m.chatId,
      'messageId': m.id,
      'senderId': m.senderId,
      'type': m.type.name,
      'text': text != null && text.length > 8192 ? text.substring(0, 8192) : text,
      if (media != null)
        'media': {
          'fileName': media.fileName,
          'mimeType': media.mimeType,
          'size': media.size,
          'durationMs': media.durationMs,
        },
      'createdAt': m.createdAt == null ? null : Timestamp.fromDate(m.createdAt!),
      'starredAt': FieldValue.serverTimestamp(),
    };
  }
}
