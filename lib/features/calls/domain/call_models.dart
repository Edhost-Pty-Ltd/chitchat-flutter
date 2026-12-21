import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/firestore_parsing.dart';

enum CallType { audio, video }

enum CallDocStatus { ringing, accepted, ended, rejected, missed, busy, unknown }

class CallParty {
  const CallParty({required this.uid, required this.displayName, this.photoPath, this.phoneNumber});
  final String uid;
  final String displayName;
  final String? photoPath;
  final String? phoneNumber;
  factory CallParty.fromMap(Map<String, dynamic> m) => CallParty(
        uid: m['uid'] as String? ?? '',
        displayName: m['displayName'] as String? ?? 'Someone',
        photoPath: readString(m['photoPath']),
        phoneNumber: readString(m['phoneNumber']),
      );
}

/// calls/{callId} (written by functions only).
class CallDoc {
  const CallDoc({
    required this.id,
    required this.callerId,
    required this.calleeId,
    required this.type,
    required this.status,
    required this.room,
    required this.caller,
    required this.callee,
    this.participants = const [],
    this.ringingFor = const [],
    this.heldBy = const {},
    this.mergedInto,
    this.createdAt,
    this.answeredAt,
    this.reachedAt,
  });
  /// The callee's phone acknowledged the invitation (functions ackCall).
  final DateTime? reachedAt;
  final String id;
  final String callerId;
  final String calleeId;
  final CallType type;
  final CallDocStatus status;
  final String room;
  final CallParty caller;
  final CallParty callee;

  /// Everyone entitled to the room: the original pair plus people added
  /// mid-call (group call).
  final List<String> participants;

  /// Uids still being rung (added participants that have not answered).
  final List<String> ringingFor;

  /// Uids that put this call on hold (call waiting, functions holdCall).
  final Set<String> heldBy;

  /// This call was merged into that one (functions mergeCalls): move there.
  final String? mergedInto;
  final DateTime? createdAt;
  final DateTime? answeredAt;

  bool get isLive => status == CallDocStatus.ringing || status == CallDocStatus.accepted;

  factory CallDoc.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return CallDoc(
      id: d.id,
      callerId: m['callerId'] as String? ?? '',
      calleeId: m['calleeId'] as String? ?? '',
      type: m['type'] == 'video' ? CallType.video : CallType.audio,
      status: CallDocStatus.values.firstWhere((s) => s.name == m['status'], orElse: () => CallDocStatus.unknown),
      room: m['room'] as String? ?? 'call_${d.id}',
      caller: CallParty.fromMap(readMap(m['caller'])),
      callee: CallParty.fromMap(readMap(m['callee'])),
      participants: readStringList(m['participants']),
      ringingFor: readStringList(m['ringingFor']),
      heldBy: readMap(m['heldBy']).keys.toSet(),
      mergedInto: readString(m['mergedInto']),
      createdAt: readTime(m['createdAt']),
      answeredAt: readTime(m['answeredAt']),
      reachedAt: readTime(m['reachedAt']),
    );
  }
}

/// users/{uid}/callHistory/{callId}
class CallHistoryEntry {
  const CallHistoryEntry({
    required this.callId,
    required this.otherUid,
    required this.otherName,
    this.otherPhotoPath,
    required this.type,
    required this.direction,
    required this.status,
    this.durationSec,
    this.createdAt,
    this.seen = true,
    this.participants = const [],
    this.otherNames = const {},
    this.ongoing = false,
  });

  final String callId;
  final String otherUid;
  final String otherName;
  final String? otherPhotoPath;
  final CallType type;
  /// incoming | outgoing
  final String direction;
  /// completed | missed | rejected | busy | no_answer
  final String status;
  final int? durationSec;
  final DateTime? createdAt;
  final bool seen;

  /// Group calls: everyone else on it (empty for a 1:1 call).
  final List<String> participants;

  /// Their names on the server, for anyone this phone cannot name.
  final Map<String, String> otherNames;

  /// The call is still going (I missed being added): I can join it. Older
  /// than calls live (3 h) counts as over.
  final bool ongoing;
  bool get isGroup => participants.length > 1;
  bool get stillGoing =>
      ongoing && (createdAt == null || DateTime.now().difference(createdAt!) < const Duration(hours: 3));

  bool get missed => status == 'missed';
  bool get incoming => direction == 'incoming';

  factory CallHistoryEntry.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) => CallHistoryEntry.fromMap(d.id, d.data() ?? const {});

  factory CallHistoryEntry.fromMap(String callId, Map<String, dynamic> m, {bool pending = false}) {
    return CallHistoryEntry(
      callId: callId,
      otherUid: m['otherUid'] as String? ?? '',
      otherName: m['otherName'] as String? ?? 'Unknown',
      otherPhotoPath: readString(m['otherPhotoPath']),
      type: m['type'] == 'video' ? CallType.video : CallType.audio,
      direction: m['direction'] as String? ?? 'outgoing',
      status: m['status'] as String? ?? 'completed',
      durationSec: (m['durationSec'] as num?)?.toInt(),
      createdAt: readTime(m['createdAt']),
      seen: m['seen'] != false,
      participants: readStringList(m['participants']),
      otherNames: {
        for (final e in readMap(m['otherNames']).entries)
          if (e.value is String) e.key: e.value as String,
      },
      ongoing: m['ongoing'] == true,
    );
  }
}
