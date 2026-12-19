import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/firestore_parsing.dart';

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

  bool get isVoice => type == StatusType.voice;
  bool get isText => type == StatusType.text;
  bool get isVideo => type == StatusType.video;
  bool get expired => !archived && expiresAt != null && expiresAt!.isBefore(DateTime.now());

  /// How long the viewer shows this item (RN: 5 s for photos and text).
  Duration get showFor {
    if (isVideo || isVoice) {
      final ms = durationMs ?? 15000;
      return Duration(milliseconds: ms.clamp(1000, 60000));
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
