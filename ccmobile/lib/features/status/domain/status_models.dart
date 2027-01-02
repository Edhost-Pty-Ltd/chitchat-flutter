import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/firestore_parsing.dart';
import 'status_stickers.dart';

enum StatusType { text, image, video, voice }

/// statuses/{id}. Written by the owner within firestore.rules (24 h max).
class StatusItem {
  const StatusItem({
    required this.id,
    required this.ownerId,
    required this.type,
    this.ownerName,
    this.text,
    this.mediaPath,
    this.thumbPath,
    this.caption,
    this.backgroundColor,
    this.textColor,
    this.durationMs,
    this.viewers = const [],
    this.audience = 'contacts',
    this.allowReshare = false,
    this.resharedFrom,
    this.createdAt,
    this.expiresAt,
    this.overlayPath,
    this.muted = false,
    this.mentions = const [],
    this.mentionNames = const [],
    this.viewCount,
    this.archived = false,
    this.closeFriends = false,
    this.interactives = const [],
    this.audioPath,
    this.audioName,
    this.audioStartMs,
    this.audioMs,
    this.pollCounts = const {},
    this.stats,
    this.audienceSize,
  });

  final String id;
  final String ownerId;
  final String? ownerName;
  final StatusType type;
  final String? text;
  final String? mediaPath;
  final String? thumbPath;
  final String? caption;
  final int? backgroundColor;
  final int? textColor;
  final int? durationMs;
  final List<String> viewers;
  final String audience;
  final bool allowReshare;
  final String? resharedFrom;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  /// Transparent PNG (text, drawing, stickers, @mentions) laid over a video.
  final String? overlayPath;

  /// Video posted without sound.
  final bool muted;

  /// People tagged with @ (uids, and their names as shown when posting).
  final List<String> mentions;
  final List<String> mentionNames;

  /// Views when it expired (status archive only).
  final int? viewCount;

  /// Read from users/{uid}/statusArchive (expired, owner-only).
  final bool archived;

  /// Posted to my Close friends list (green ring for the people who see it).
  final bool closeFriends;

  /// Poll, question, link and place stickers.
  final List<StatusSticker> interactives;

  /// Background audio from the owner's device (a short clip) and its title.
  final String? audioPath;
  final String? audioName;
  final int? audioStartMs;
  final int? audioMs;

  /// Votes per option for each poll sticker (kept by functions).
  final Map<String, Object?> pollCounts;

  /// Insights numbers when it expired (status archive only).
  final StatusStats? stats;

  /// How many people could see it (archive; live ones use [viewers]).
  final int? audienceSize;

  int get audienceCount => audienceSize ?? viewers.length;

  PollTally tallyFor(StatusSticker s) => PollTally.fromField(pollCounts[s.id], s.options.length);

  bool get isVoice => type == StatusType.voice;
  bool get isText => type == StatusType.text;
  bool get isVideo => type == StatusType.video;
  bool get expired => !archived && expiresAt != null && expiresAt!.isBefore(DateTime.now());

  /// Longest status video (1 min 30 s). Voice statuses stay at 60 s.
  static const maxVideo = Duration(seconds: 90);

  /// How long the viewer shows this item (RN: 5 s for photos and text).
  Duration get showFor {
    if (isVideo || isVoice) {
      final ms = durationMs ?? 15000;
      final cap = isVideo ? maxVideo.inMilliseconds : 60000;
      return Duration(milliseconds: ms.clamp(1000, cap));
    }
    return const Duration(seconds: 5);
  }

  factory StatusItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc, {bool archived = false}) {
    final m = doc.data() ?? const {};
    return StatusItem(
      id: doc.id,
      ownerId: readString(m['ownerId']) ?? '',
      ownerName: readString(m['ownerName']),
      type: switch (m['type']) {
        'image' => StatusType.image,
        'video' => StatusType.video,
        'voice' => StatusType.voice,
        _ => StatusType.text,
      },
      text: readString(m['text']),
      mediaPath: readString(m['mediaPath']),
      thumbPath: readString(m['thumbPath']),
      caption: readString(m['caption']),
      backgroundColor: (m['backgroundColor'] as num?)?.toInt(),
      textColor: (m['textColor'] as num?)?.toInt(),
      durationMs: (m['durationMs'] as num?)?.toInt(),
      viewers: readStringList(m['viewers']),
      audience: readString(m['audience']) ?? 'contacts',
      allowReshare: readBool(m['allowReshare']),
      resharedFrom: readString(m['resharedFrom']),
      createdAt: readTime(m['createdAt']),
      expiresAt: readTime(m['expiresAt']),
      overlayPath: readString(m['overlayPath']),
      muted: readBool(m['muted']),
      mentions: readStringList(m['mentions']),
      mentionNames: readStringList(m['mentionNames']),
      viewCount: (m['viewCount'] as num?)?.toInt(),
      archived: archived,
      closeFriends: readBool(m['closeFriends']),
      interactives: StatusSticker.parseList(m['interactives']),
      audioPath: readString(m['audioPath']),
      audioName: readString(m['audioName']),
      audioStartMs: (m['audioStartMs'] as num?)?.toInt(),
      audioMs: (m['audioMs'] as num?)?.toInt(),
      pollCounts: m['pollCounts'] is Map ? Map<String, Object?>.from(m['pollCounts'] as Map) : const {},
      stats: m['stats'] is Map ? StatusStats.fromMap(m['stats']) : null,
      audienceSize: (m['audienceSize'] as num?)?.toInt(),
    );
  }

  factory StatusItem.archivedDoc(DocumentSnapshot<Map<String, dynamic>> doc) => StatusItem.fromDoc(doc, archived: true);

  /// The snapshot stored on a reply message (`statusReply`).
  Map<String, dynamic> toReply() => {
        'statusId': id,
        'ownerId': ownerId,
        'type': type.name,
        if (text != null) 'text': text,
        if (caption != null) 'caption': caption,
        if (mediaPath != null) 'mediaPath': mediaPath,
        if (thumbPath != null) 'thumbPath': thumbPath,
        if (backgroundColor != null) 'backgroundColor': backgroundColor,
      };
}

/// Someone tagged with @ in a status.
typedef StatusMention = ({String uid, String name});

/// All active statuses of one person, oldest first (viewer order).
class StatusGroup {
  const StatusGroup({required this.ownerId, required this.items});

  final String ownerId;
  final List<StatusItem> items;

  StatusItem get latest => items.last;
  DateTime? get latestAt => latest.createdAt;
}

/// statuses/{id}/views/{viewerUid}
class StatusView {
  const StatusView({required this.viewerUid, this.viewerName, this.viewedAt});

  final String viewerUid;
  final String? viewerName;
  final DateTime? viewedAt;
}

/// statuses/{id}/reactions/{uid}
class StatusReaction {
  const StatusReaction({required this.uid, this.emoji, this.liked = false, this.reactorName, this.at});

  final String uid;
  final String? emoji;
  final bool liked;
  final String? reactorName;
  final DateTime? at;
}

/// Text-status backgrounds (RN CreateStatusModal TBGS: background, text).
const kStatusColours = <({int bg, int fg})>[
  (bg: 0xFF1A7FE8, fg: 0xFFFFFFFF),
  (bg: 0xFF7C3AED, fg: 0xFFFFFFFF),
  (bg: 0xFFDB2777, fg: 0xFFFFFFFF),
  (bg: 0xFF16A34A, fg: 0xFFFFFFFF),
  (bg: 0xFFEA580C, fg: 0xFFFFFFFF),
  (bg: 0xFF0891B2, fg: 0xFFFFFFFF),
  (bg: 0xFFD97706, fg: 0xFF000000),
  (bg: 0xFF1E293B, fg: 0xFFFFFFFF),
];

/// statuses/{id}/pollVotes/{uid}: who voted for what (the owner reads all).
class StatusPollVote {
  const StatusPollVote({required this.uid, required this.stickerId, required this.option, this.name, this.at});
  final String uid;
  final String stickerId;
  final int option;
  final String? name;
  final DateTime? at;
}

/// statuses/{id}/answers/{uid}: a private answer to a question sticker.
class StatusAnswer {
  const StatusAnswer({required this.uid, required this.stickerId, required this.text, this.name, this.at});
  final String uid;
  final String stickerId;
  final String text;
  final String? name;
  final DateTime? at;
}

/// A status waiting to be posted (users/{uid}/scheduledStatuses/{id}).
class ScheduledStatus {
  const ScheduledStatus({
    required this.id,
    required this.type,
    required this.publishAt,
    this.text,
    this.caption,
    this.mediaPath,
    this.thumbPath,
    this.backgroundColor,
    this.closeFriends = false,
    this.audienceCount = 0,
  });
  final String id;
  final StatusType type;
  final DateTime publishAt;
  final String? text;
  final String? caption;
  final String? mediaPath;
  final String? thumbPath;
  final int? backgroundColor;
  final bool closeFriends;
  final int audienceCount;

  factory ScheduledStatus.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data() ?? const {};
    return ScheduledStatus(
      id: doc.id,
      type: switch (m['type']) {
        'image' => StatusType.image,
        'video' => StatusType.video,
        'voice' => StatusType.voice,
        _ => StatusType.text,
      },
      publishAt: readTime(m['publishAt']) ?? DateTime.now(),
      text: readString(m['text']),
      caption: readString(m['caption']),
      mediaPath: readString(m['mediaPath']),
      thumbPath: readString(m['thumbPath']),
      backgroundColor: (m['backgroundColor'] as num?)?.toInt(),
      closeFriends: readBool(m['closeFriends']),
      audienceCount: readStringList(m['viewers']).length,
    );
  }
}

/// What a post carries besides its picture, text and audience list: the
/// interactive stickers, a background-audio clip, the Close friends choice,
/// and a later time ("Post later").
class StatusExtras {
  const StatusExtras({
    this.closeFriends = false,
    this.stickers = const [],
    this.audio,
    this.audioName,
    this.audioStartMs,
    this.audioMs,
    this.publishAt,
  });
  final bool closeFriends;
  final List<StatusSticker> stickers;

  /// A clip already cut to its length (see status_audio.dart).
  final File? audio;
  final String? audioName;
  final int? audioStartMs;
  final int? audioMs;

  /// Null: post now.
  final DateTime? publishAt;

  StatusExtras copyWith({DateTime? publishAt}) => StatusExtras(
        closeFriends: closeFriends,
        stickers: stickers,
        audio: audio,
        audioName: audioName,
        audioStartMs: audioStartMs,
        audioMs: audioMs,
        publishAt: publishAt ?? this.publishAt,
      );
}
