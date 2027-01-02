import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/utils/firestore_parsing.dart';
import '../../business/domain/business_hours.dart' show ensureTimeZones;
import 'calendar_chat.dart' show mirrorReminder, unmirrorReminder;
import 'repeat_rule.dart';

/// meetings/{id}, written by the createMeeting / endMeeting functions.
class Meeting {
  const Meeting({
    required this.id,
    required this.title,
    required this.organizerId,
    required this.participants,
    required this.startsAt,
    required this.endsAt,
    this.organizerName,
    this.type = 'online',
    this.reminders = const [60, 15],
    this.locationName,
    this.locationAddress,
    this.lat,
    this.lng,
    this.notes = '',
    this.room,
    this.status = 'scheduled',
    this.description = '',
    this.hosts = const [],
    this.guestAccess = false,
    this.accessCode,
    this.locked = false,
    this.seriesId,
    this.repeatLabel,
    this.seriesStopped = false,
  });

  final String id;
  final String title;
  final String organizerId;
  final String? organizerName;
  final List<String> participants;
  final DateTime startsAt;
  final DateTime endsAt;
  final String type;
  final List<int> reminders;
  final String? locationName;
  final String? locationAddress;
  final double? lat;
  final double? lng;
  final String notes;
  final String? room;

  /// scheduled → active → ended | cancelled | expired (functions meetings.service.ts).
  final String status;
  final String description;
  final List<String> hosts;

  /// People without an invite may ask to join from the web with [accessCode].
  final bool guestAccess;
  final String? accessCode;
  final bool locked;

  /// One meeting of a repeating series (meetingSeries/{seriesId}).
  final String? seriesId;

  /// "Every Tuesday at 08:30".
  final String? repeatLabel;

  /// The organiser stopped the series: no more meetings are scheduled.
  final bool seriesStopped;
  bool get repeats => seriesId != null;

  bool get inPerson => type == 'in-person';

  /// Over for good: nobody can join any more.
  bool get ended =>
      status == 'ended' || status == 'cancelled' || status == 'expired';
  bool get cancelled => status == 'cancelled';
  bool isHost(String? uid) =>
      uid != null && (uid == organizerId || hosts.contains(uid));

  /// The invitation link; opens the web meeting app (chitchat-meetings.netlify.app).
  String get webUrl => meetingWebUrl(id);

  /// Access code shown as XXXX-XXXX.
  String? get prettyAccessCode {
    final c = accessCode;
    if (c == null || c.length != 8) return c;
    return '${c.substring(0, 4)}-${c.substring(4)}';
  }

  /// Text for Copy / Share: title, link and, with guests on, the code.
  String get invitation => [
    title,
    webUrl,
    if (guestAccess && prettyAccessCode != null)
      'Access code: $prettyAccessCode',
  ].join('\n');
  bool isLive([DateTime? now]) {
    final t = now ?? DateTime.now();
    return !ended && !t.isBefore(startsAt) && t.isBefore(endsAt);
  }

  bool isPast([DateTime? now]) =>
      ended || !(now ?? DateTime.now()).isBefore(endsAt);
  Duration get duration => endsAt.difference(startsAt);

  factory Meeting.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data() ?? const {};
    final loc = readMap(m['location']);
    return Meeting(
      id: doc.id,
      title: readString(m['title']) ?? 'Meeting',
      organizerId: readString(m['organizerId']) ?? '',
      organizerName: readString(m['organizerName']),
      participants: readStringList(m['participants']),
      startsAt: readTime(m['startsAt']) ?? DateTime.now(),
      endsAt: readTime(m['endsAt']) ?? DateTime.now(),
      type: readString(m['type']) ?? 'online',
      reminders:
          (m['reminders'] as List?)
              ?.whereType<num>()
              .map((n) => n.toInt())
              .toList() ??
          const [60, 15],
      locationName: readString(loc['name']),
      locationAddress: readString(loc['address']),
      lat: (loc['lat'] as num?)?.toDouble(),
      lng: (loc['lng'] as num?)?.toDouble(),
      notes: m['notes'] as String? ?? '',
      room: readString(m['room']),
      status: readString(m['status']) ?? 'scheduled',
      description: readString(m['description']) ?? '',
      hosts: readStringList(m['hosts']),
      guestAccess: m['guestAccess'] == true,
      accessCode: readString(m['accessCode']),
      locked: m['locked'] == true,
      seriesId: readString(m['seriesId']),
      repeatLabel: readString(readMap(m['repeat'])['label']),
      seriesStopped: m['seriesStopped'] == true,
    );
  }
}

/// The web meeting app (ccweb/apps/meetings).
const kMeetingsWebBase = String.fromEnvironment(
  'MEETINGS_WEB_URL',
  defaultValue: 'https://chitchat-meetings.netlify.app',
);
String meetingWebUrl(String meetingId) =>
    '$kMeetingsWebBase/meeting/$meetingId';

/// A personal reminder kept on this phone only (RN cc_calendar_reminders_v1).
class Reminder {
  const Reminder({
    required this.id,
    required this.title,
    required this.at,
    this.note = '',
  });

  final String id;
  final String title;
  final String note;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'note': note,
    'at': at.toIso8601String(),
  };
  factory Reminder.fromJson(Map<String, dynamic> j) => Reminder(
    id: j['id'] as String,
    title: j['title'] as String,
    note: j['note'] as String? ?? '',
    at: DateTime.parse(j['at'] as String),
  );
}

/// RN REMINDER_MILESTONES: minutes before the start.
const kMeetingReminders = [60, 30, 15, 10];

class MeetingRepository {
  MeetingRepository(this._db, this._api, this._prefs);

  final FirebaseFirestore _db;
  final FunctionsApi _api;
  final SharedPreferences _prefs;
  final _notifications = FlutterLocalNotificationsPlugin();
  static const _remindersKey = 'cc_calendar_reminders_v1';
  static const _channel = AndroidNotificationDetails(
    'reminders',
    'Reminders',
    channelDescription: 'Meeting and personal reminders',
    importance: Importance.high,
    priority: Priority.high,
  );

  Stream<List<Meeting>> watchMine(String uid) => _db
      .collection('meetings')
      .where('participants', arrayContains: uid)
      .orderBy('startsAt')
      .snapshots()
      .map((q) => q.docs.map(Meeting.fromDoc).toList());

  Stream<Meeting?> watch(String id) => _db
      .collection('meetings')
      .doc(id)
      .snapshots()
      .map((d) => d.exists ? Meeting.fromDoc(d) : null);

  Future<String> create({
    required String title,
    required List<String> invitees,
    required DateTime startsAt,
    required DateTime endsAt,
    required String type,
    String? locationName,
    String? locationAddress,
    double? lat,
    double? lng,
    String? notes,
    String? chatId,
    bool guestAccess = false,
    bool instant = false,
    RepeatRule? repeat,
  }) => _api.createMeeting({
    'chatId': ?chatId,
    'title': title,
    'participants': invitees,
    'guestAccess': guestAccess,
    if (instant) ...{
      'instant': true,
      'durationMinutes': endsAt
          .difference(startsAt)
          .inMinutes
          .clamp(5, 24 * 60),
    } else ...{
      'startsAt': startsAt.millisecondsSinceEpoch,
      'endsAt': endsAt.millisecondsSinceEpoch,
    },
    if (repeat != null && !instant)
      'repeat': {
        'days': (repeat.days.toList()..sort()),
        'offsetMinutes': startsAt.timeZoneOffset.inMinutes,
        'until': ?repeat.untilMs,
      },
    'type': type,
    'reminders': kMeetingReminders,
    if (locationName != null && locationName.isNotEmpty)
      'location': {
        'name': locationName,
        if (locationAddress != null && locationAddress.isNotEmpty)
          'address': locationAddress,
        // Picked on the map: invitees get a map and directions.
        if (lat != null && lng != null) 'lat': lat,
        if (lat != null && lng != null) 'lng': lng,
      },
    if (notes != null && notes.isNotEmpty) 'notes': notes,
  });

  Future<void> end(String id) => _api.endMeeting(id);
  /// [series]: this meeting and every later one of its series.
  Future<void> cancel(String id, {bool series = false}) =>
      _api.cancelMeeting(id, series: series);

  /// The meeting in the browser, already signed in as me when the server
  /// allows it (invited, on my phone); otherwise the plain link (QR or guest).
  Future<Uri> browserUrl(String id) async {
    final plain = meetingWebUrl(id);
    try {
      final code = await _api.createMeetingSignInLink(id);
      return Uri.parse('$plain#signin=$code');
    } catch (_) {
      return Uri.parse(plain);
    }
  }

  Future<void> setGuestAccess(String id, bool on) =>
      _api.updateMeetingSettings(id, guestAccess: on);

  // ── Local notifications ──
  int _notificationId(String key) => key.hashCode & 0x7fffffff;

  // ignore: unused_element -- kept for when per-device reminders are re-enabled
  Future<void> _schedule(
    String key,
    DateTime at,
    String title,
    String body,
  ) async {
    if (!at.isAfter(DateTime.now())) return;
    ensureTimeZones();
    await _notifications.zonedSchedule(
      id: _notificationId(key),
      scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
      notificationDetails: const NotificationDetails(
        android: _channel,
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
      ),
      // Inexact: no SCHEDULE_EXACT_ALARM permission needed; Android may delay a few minutes.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: title,
      body: body,
    );
  }

  /// Schedule this device's reminders for upcoming meetings (and cancel ended
  /// ones). Safe to call on every change: ids are stable per meeting+offset.
  ///
  /// ChitChat Calendar now messages (with a push) at 60, 30, 15, 10, 5 and
  /// 2 minutes and at the start, so the phone's own alarms would come twice:
  /// any scheduled earlier are cancelled.
  Future<void> syncMeetingReminders(List<Meeting> meetings) async {
    // Desktop never schedules them (ChitChat Calendar messages instead), and
    // the Windows plugin throws until it is initialised.
    if (PlatformInfo.isDesktop) return;
    for (final m in meetings) {
      for (final minutes in {...m.reminders, ...kMeetingReminders}) {
        await _notifications.cancel(
          id: _notificationId('meeting:${m.id}:$minutes'),
        );
      }
    }
  }

  List<Reminder> reminders() {
    final raw = _prefs.getString(_remindersKey);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List)
          .map((j) => Reminder.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveReminders(List<Reminder> list) => _prefs.setString(
    _remindersKey,
    jsonEncode(list.map((r) => r.toJson()).toList()),
  );

  Future<Reminder> addReminder({
    required String title,
    required String note,
    required DateTime at,
  }) async {
    // ChitChat Calendar messages for it (calendar_chat.dart mirrorReminder).
    final r = Reminder(id: const Uuid().v4(), title: title, note: note, at: at);
    await _saveReminders([...reminders(), r]);
    return r;
  }

  Future<void> deleteReminder(String id) async {
    if (!PlatformInfo.isDesktop) {
      await _notifications.cancel(id: _notificationId('reminder:$id'));
    }
    await _saveReminders(reminders().where((r) => r.id != id).toList());
  }
}

final meetingRepositoryProvider = Provider<MeetingRepository>(
  (ref) => MeetingRepository(
    ref.watch(firestoreProvider),
    ref.watch(functionsApiProvider),
    ref.watch(sharedPrefsProvider),
  ),
);

final meetingsProvider = StreamProvider<List<Meeting>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  final repo = ref.watch(meetingRepositoryProvider);
  return repo.watchMine(uid).map((list) {
    // Reminders are best effort; a failure must not hide the calendar.
    repo.syncMeetingReminders(list).catchError((_) {});
    return list;
  });
});

final meetingProvider = StreamProvider.family<Meeting?, String>(
  (ref, id) => ref.watch(meetingRepositoryProvider).watch(id),
);

class RemindersController extends Notifier<List<Reminder>> {
  @override
  List<Reminder> build() => ref.read(meetingRepositoryProvider).reminders();

  Future<void> add({
    required String title,
    required String note,
    required DateTime at,
  }) async {
    final r = await ref
        .read(meetingRepositoryProvider)
        .addReminder(title: title, note: note, at: at);
    state = ref.read(meetingRepositoryProvider).reminders();
    // On the server too, so ChitChat Calendar messages an hour before.
    final uid = ref.read(currentUidProvider);
    if (uid != null) {
      unawaited(
        mirrorReminder(ref.read(firestoreProvider), uid, r).catchError((_) {}),
      );
    }
  }

  Future<void> remove(String id) async {
    await ref.read(meetingRepositoryProvider).deleteReminder(id);
    state = ref.read(meetingRepositoryProvider).reminders();
    final uid = ref.read(currentUidProvider);
    if (uid != null) {
      unawaited(
        unmirrorReminder(
          ref.read(firestoreProvider),
          uid,
          id,
        ).catchError((_) {}),
      );
    }
  }
}

final remindersProvider = NotifierProvider<RemindersController, List<Reminder>>(
  RemindersController.new,
);
