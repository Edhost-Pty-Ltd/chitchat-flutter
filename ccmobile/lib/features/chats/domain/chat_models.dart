import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../core/utils/firestore_parsing.dart';
import 'message_status.dart' show rawStatus;

part 'chat_models.freezed.dart';

enum ChatType { direct, group }

@freezed
abstract class LastMessage with _$LastMessage {
  const factory LastMessage({
    required String id,
    required String text,
    required String type,
    required String senderId,
    DateTime? at,

    /// A reply to a status (the chat list shows the status icon first).
    @Default(false) bool statusReply,
  }) = _LastMessage;

  static LastMessage? fromMap(Object? v) {
    final m = readMap(v);
    if (m.isEmpty) return null;
    return LastMessage(
      id: m['id'] as String? ?? '',
      text: m['text'] as String? ?? '',
      type: m['type'] as String? ?? 'text',
      senderId: m['senderId'] as String? ?? '',
      at: readTime(m['at']),
      statusReply: m['statusReply'] == true,
    );
  }
}

/// The latest reaction in a chat, on the inbox rows of the message's author
/// and of the reactor (functions syncReactionPreview).
@immutable
class LastReaction {
  const LastReaction({required this.by, required this.emoji, required this.messageId, this.snippet = '', this.at});
  final String by;
  final String emoji;
  final String messageId;

  /// Preview of the message reacted to.
  final String snippet;
  final DateTime? at;

  static LastReaction? fromMap(Object? v) {
    final m = readMap(v);
    final by = readString(m['by']);
    final emoji = readString(m['emoji']);
    if (by == null || emoji == null) return null;
    return LastReaction(
      by: by,
      emoji: emoji,
      messageId: readString(m['messageId']) ?? '',
      snippet: readString(m['snippet']) ?? '',
      at: readTime(m['at']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LastReaction && other.by == by && other.emoji == emoji && other.messageId == messageId && other.at == at;

  @override
  int get hashCode => Object.hash(by, emoji, messageId, at);
}

/// One row of the chat list: users/{uid}/inbox/{chatId}.
@freezed
abstract class InboxEntry with _$InboxEntry {
  const InboxEntry._();
  const factory InboxEntry({
    required String chatId,
    required ChatType type,
    String? otherUid,
    String? title,
    String? photoPath,
    LastMessage? lastMessage,
    LastReaction? lastReaction,
    @Default(0) int unreadCount,
    @Default(false) bool pinned,
    @Default(false) bool archived,
    @Default(false) bool hidden,
    @Default(false) bool removed,
    DateTime? mutedUntil,
    DateTime? clearedAt,
    DateTime? updatedAt,
    @Default(<String>[]) List<String> labelIds,
    /// Read with read receipts off: messages up to here were read privately
    /// and never get a receipt, even if receipts are turned on again.
    DateTime? privateReadAt,
    /// Receipts of my latest message, on my own row (functions
    /// onMessageUpdated): which message, and delivered | read. Applies only
    /// while it is still the last message. See message_status.dart.
    String? lastStatusId,
    String? lastStatus,
    /// Someone @mentioned me in this group since I last read it (functions
    /// onMessageCreated; cleared when I read the chat).
    @Default(false) bool mentioned,
  }) = _InboxEntry;

  factory InboxEntry.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) => InboxEntry.fromMap(doc.id, doc.data() ?? const {});

  factory InboxEntry.fromMap(String chatId, Map<String, dynamic> m, {bool pending = false}) {
    return InboxEntry(
      chatId: chatId,
      type: m['type'] == 'group' ? ChatType.group : ChatType.direct,
      otherUid: readString(m['otherUid']),
      title: readString(m['title']),
      photoPath: readString(m['photoPath']),
      lastMessage: LastMessage.fromMap(m['lastMessage']),
      lastReaction: LastReaction.fromMap(m['lastReaction']),
      unreadCount: readInt(m['unreadCount']),
      mentioned: readBool(m['mentioned']),
      pinned: readBool(m['pinned']),
      archived: readBool(m['archived']),
      hidden: readBool(m['hidden']),
      removed: readBool(m['removed']),
      mutedUntil: readTime(m['mutedUntil']),
      clearedAt: readTime(m['clearedAt']),
      updatedAt: readTime(m['updatedAt']),
      labelIds: readStringList(m['labelIds']),
      privateReadAt: readTime(m['privateReadAt']),
      lastStatusId: readString(readMap(m['lastStatus'])['id']),
      lastStatus: readString(readMap(m['lastStatus'])['status']),
    );
  }

  bool get isGroup => type == ChatType.group;
  bool get isMuted => mutedUntil != null && mutedUntil!.isAfter(DateTime.now());
}

/// chats/{chatId}
@freezed
abstract class ChatInfo with _$ChatInfo {
  const ChatInfo._();
  const factory ChatInfo({
    required String id,
    required ChatType type,
    @Default(<String>[]) List<String> members,
    @Default(<String>[]) List<String> admins,
    String? groupName,
    String? groupPhotoPath,
    @Default('') String description,
    @Default(false) bool onlyAdminsCanSend,
    @Default(true) bool onlyAdminsCanEditInfo,
    String? createdBy,
    DateTime? createdAt,
    /// Disappearing-messages timer in seconds (0 = off).
    @Default(0) int disappearAfterSec,
  }) = _ChatInfo;

  factory ChatInfo.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) => ChatInfo.fromMap(doc.id, doc.data() ?? const {});

  factory ChatInfo.fromMap(String id, Map<String, dynamic> m, {bool pending = false}) {
    final settings = readMap(m['settings']);
    return ChatInfo(
      id: id,
      type: m['type'] == 'group' ? ChatType.group : ChatType.direct,
      members: readStringList(m['members']),
      admins: readStringList(m['admins']),
      groupName: readString(m['groupName']),
      groupPhotoPath: readString(m['groupPhotoPath']),
      description: m['description'] as String? ?? '',
      onlyAdminsCanSend: readBool(settings['onlyAdminsCanSend']),
      onlyAdminsCanEditInfo: readBool(settings['onlyAdminsCanEditInfo'], true),
      createdBy: readString(m['createdBy']),
      createdAt: readTime(m['createdAt']),
      disappearAfterSec: readInt(m['disappearAfterSec']),
    );
  }

  bool get isGroup => type == ChatType.group;
  bool isAdmin(String uid) => admins.contains(uid);
  /// The other person; me in my own chat ("Name (You)").
  String? otherMember(String me) {
    final other = members.firstWhere((m) => m != me, orElse: () => '');
    if (other.isNotEmpty) return other;
    return members.contains(me) ? me : null;
  }
}

enum MessageType { text, image, video, voice, file, location, contact, poll, catalog, order, meeting, call, tasks, reminder, sticker, gif, system, unknown }

MessageType parseMessageType(Object? v) =>
    MessageType.values.firstWhere((t) => t.name == v, orElse: () => MessageType.unknown);

@freezed
abstract class MediaInfo with _$MediaInfo {
  const MediaInfo._();

  static const _audioExtensions = {'mp3', 'm4a', 'aac', 'wav', 'ogg', 'oga', 'opus', 'flac', 'amr', 'wma', 'aiff'};

  /// An audio file sent as a document (not a recorded voice note).
  bool get isAudioFile {
    if ((mimeType ?? '').startsWith('audio/')) return true;
    final name = (fileName ?? path).toLowerCase();
    return name.contains('.') && _audioExtensions.contains(name.split('.').last);
  }
  const factory MediaInfo({
    required String path,
    String? thumbPath,
    String? fileName,
    int? size,
    String? mimeType,
    int? durationMs,
    int? width,
    int? height,
    @Default(<double>[]) List<double> waveform,
  }) = _MediaInfo;

  static MediaInfo? fromMap(Object? v) {
    final m = readMap(v);
    final path = readString(m['path']);
    if (path == null) return null;
    return MediaInfo(
      path: path,
      thumbPath: readString(m['thumbPath']),
      fileName: readString(m['fileName']),
      size: m['size'] is num ? (m['size'] as num).toInt() : null,
      mimeType: readString(m['mimeType']),
      durationMs: m['durationMs'] is num ? (m['durationMs'] as num).toInt() : null,
      width: m['width'] is num ? (m['width'] as num).toInt() : null,
      height: m['height'] is num ? (m['height'] as num).toInt() : null,
      waveform: m['waveform'] is List ? (m['waveform'] as List).whereType<num>().map((e) => e.toDouble()).toList() : const [],
    );
  }

  Map<String, dynamic> toMap() => {
        'path': path,
        'thumbPath': ?thumbPath,
        'fileName': ?fileName,
        'size': ?size,
        'mimeType': ?mimeType,
        'durationMs': ?durationMs,
        'width': ?width,
        'height': ?height,
        if (waveform.isNotEmpty) 'waveform': waveform,
      };
}

@freezed
abstract class ReplyRef with _$ReplyRef {
  const factory ReplyRef({
    required String messageId,
    required String senderId,
    required String type,
    String? text,
  }) = _ReplyRef;

  static ReplyRef? fromMap(Object? v) {
    final m = readMap(v);
    final id = readString(m['messageId']);
    if (id == null) return null;
    return ReplyRef(
      messageId: id,
      senderId: m['senderId'] as String? ?? '',
      type: m['type'] as String? ?? 'text',
      text: readString(m['text']),
    );
  }
}

@freezed
abstract class PollOption with _$PollOption {
  const factory PollOption({required String id, required String text}) = _PollOption;
}

@freezed
abstract class Poll with _$Poll {
  const factory Poll({
    required String question,
    required List<PollOption> options,
    @Default(false) bool multiple,
    /// Nobody sees who voted for what (rules: members read only their own vote).
    @Default(false) bool anonymous,
    /// Voters put the options in order (counted by instant runoff).
    @Default(false) bool ranked,
    /// Voting stops then (rules refuse later votes).
    DateTime? closesAt,
  }) = _Poll;

  static Poll? fromMap(Object? v) {
    final m = readMap(v);
    if (m.isEmpty) return null;
    return Poll(
      question: m['question'] as String? ?? '',
      multiple: readBool(m['multiple']),
      anonymous: readBool(m['anonymous']),
      ranked: readBool(m['ranked']),
      closesAt: readTime(m['closesAt']),
      options: ((m['options'] as List?) ?? const [])
          .map((o) => readMap(o))
          .map((o) => PollOption(id: o['id'] as String? ?? '', text: o['text'] as String? ?? ''))
          .toList(),
    );
  }
}

@freezed
abstract class ChatMessage with _$ChatMessage {
  const ChatMessage._();
  const factory ChatMessage({
    required String id,
    required String chatId,
    required String senderId,
    required MessageType type,
    String? subtype,
    String? text,
    MediaInfo? media,
    ReplyRef? replyTo,
    @Default(false) bool forwarded,
    Map<String, dynamic>? location,
    Map<String, dynamic>? contact,
    Poll? poll,
    Map<String, dynamic>? catalogItem,
    Map<String, dynamic>? order,
    Map<String, dynamic>? meeting,
    Map<String, dynamic>? call,
    Map<String, dynamic>? statusReply,
    /// Sticker (type sticker): {path, kind, w, h, startMs, endMs}.
    Map<String, dynamic>? sticker,
    /// GIF (type gif): {url, previewUrl, w, h, provider, id}. Tenor files only (rules).
    Map<String, dynamic>? gif,
    /// Poll results kept by the server (functions onPollVoteWritten); see poll_results.dart.
    Map<String, dynamic>? pollTally,
    /// When the chat's disappearing timer deletes this message (set by the server).
    DateTime? expiresAt,
    DateTime? createdAt,
    @Default(false) bool edited,
    @Default(false) bool deletedForEveryone,
    @Default(<String>[]) List<String> deletedFor,
    @Default(<String, DateTime>{}) Map<String, DateTime> deliveredTo,
    @Default(<String, DateTime>{}) Map<String, DateTime> readBy,
    @Default(<String, String>{}) Map<String, String> reactions,
    /// Pinned to the top of the chat (any member can pin or unpin).
    DateTime? pinnedAt,
    /// Voice note the recipient can play only once (WhatsApp "view once").
    @Default(false) bool viewOnce,
    /// Server-set: the same text went to many chats (functions scam.ts). Shows a caution.
    @Default(false) bool suspected,
    /// Who played a view-once note, and when (set by each recipient).
    @Default(<String, DateTime>{}) Map<String, DateTime> openedBy,
    /// Who played a voice message, and when (always reported, WhatsApp).
    @Default(<String, DateTime>{}) Map<String, DateTime> playedBy,
    /// Photos and videos sent together (one grid bubble, WhatsApp album).
    String? albumId,
    /// Task list (type tasks): {title, items: [{id, text}], expiresAt}.
    Map<String, dynamic>? tasks,
    /// Shared reminder (type reminder): {title, note, at, everyone}. The
    /// functions add it to the reminders of everyone it is for, so ChitChat
    /// Calendar messages them before it.
    Map<String, dynamic>? reminder,
    /// Task list: itemId -> {by, at} (set by the toggleTask function).
    @Default(<String, dynamic>{}) Map<String, dynamic> taskDone,
    /// Progress note (type tasks, subtype update): {messageId, title, items, done, total}.
    Map<String, dynamic>? taskRef,
    /// Not yet acknowledged by the server (offline / in flight).
    @Default(false) bool pending,
    /// A hidden group message (chats/{chatId}/hidden): only these members
    /// receive it, the sender included. Empty for normal messages.
    @Default(<String>[]) List<String> audience,
  }) = _ChatMessage;

  /// Only some members of the group can see it (see [audience]).
  bool get isHidden => audience.isNotEmpty;

  factory ChatMessage.fromDoc(String chatId, DocumentSnapshot<Map<String, dynamic>> doc) =>
      ChatMessage.fromMap(chatId, doc.id, doc.data() ?? const {}, pending: doc.metadata.hasPendingWrites);

  /// [pending]: not yet acknowledged by the server.
  factory ChatMessage.fromMap(String chatId, String id, Map<String, dynamic> m, {bool pending = false}) {
    return ChatMessage(
      id: id,
      chatId: chatId,
      senderId: m['senderId'] as String? ?? '',
      type: parseMessageType(m['type']),
      subtype: readString(m['subtype']),
      text: m['text'] as String?,
      media: MediaInfo.fromMap(m['media']),
      replyTo: ReplyRef.fromMap(m['replyTo']),
      forwarded: readBool(m['forwarded']),
      location: m['location'] is Map ? readMap(m['location']) : null,
      contact: m['contact'] is Map ? readMap(m['contact']) : null,
      poll: Poll.fromMap(m['poll']),
      catalogItem: m['catalogItem'] is Map ? readMap(m['catalogItem']) : null,
      order: m['order'] is Map ? readMap(m['order']) : null,
      meeting: m['meeting'] is Map ? readMap(m['meeting']) : null,
      call: m['call'] is Map ? readMap(m['call']) : null,
      statusReply: m['statusReply'] is Map ? readMap(m['statusReply']) : null,
      sticker: m['sticker'] is Map ? readMap(m['sticker']) : null,
      gif: m['gif'] is Map ? readMap(m['gif']) : null,
      pollTally: m['pollTally'] is Map ? readMap(m['pollTally']) : null,
      expiresAt: readTime(m['expiresAt']),
      createdAt: readTime(m['createdAt']),
      edited: readBool(m['edited']),
      deletedForEveryone: readBool(m['deletedForEveryone']),
      deletedFor: readStringList(m['deletedFor']),
      audience: readStringList(m['audience']),
      deliveredTo: readTimeMap(m['deliveredTo']),
      readBy: readTimeMap(m['readBy']),
      reactions: {for (final e in readMap(m['reactions']).entries) if (e.value is String) e.key: e.value as String},
      pinnedAt: readTime(m['pinnedAt']),
      viewOnce: readBool(m['viewOnce']),
      suspected: readBool(m['suspected']),
      openedBy: readTimeMap(m['openedBy']),
      playedBy: readTimeMap(m['playedBy']),
      albumId: readString(m['albumId']),
      tasks: m['tasks'] is Map ? readMap(m['tasks']) : null,
      reminder: m['reminder'] is Map ? readMap(m['reminder']) : null,
      taskDone: readMap(m['taskDone']),
      taskRef: m['taskRef'] is Map ? readMap(m['taskRef']) : null,
      pending: pending,
    );
  }

  bool get isSystem => type == MessageType.system || senderId == 'system';
  bool get hasMedia => media != null;
  bool get isAutoReply => subtype == 'auto_reply';

  /// Sent / delivered / read ticks for the sender, given the chat's other members.
  /// Raw state; screens show it through message_status.dart (privacy).
  MessageDeliveryState deliveryState(List<String> otherMembers) => rawStatus(
        pending: pending,
        acceptedByServer: createdAt != null,
        // A hidden message only goes to its audience.
        others: isHidden ? audience.where((u) => u != senderId).toList() : otherMembers,
        deliveredTo: deliveredTo,
        readBy: readBy,
      );
  /// Everyone else played this voice message.
  bool playedByAll(List<String> otherMembers) =>
      otherMembers.isNotEmpty && otherMembers.every((u) => playedBy.containsKey(u) || openedBy.containsKey(u));

  /// Emoji -> count, most popular first.
  List<MapEntry<String, int>> get reactionSummary {
    final counts = <String, int>{};
    for (final e in reactions.values) {
      counts[e] = (counts[e] ?? 0) + 1;
    }
    return counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}

enum MessageDeliveryState { sending, sent, delivered, read, failed }
