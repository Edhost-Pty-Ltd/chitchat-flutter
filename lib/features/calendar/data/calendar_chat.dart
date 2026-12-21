import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/storage/local_prefs.dart';
import 'meeting_repository.dart';

/// The ChitChat Calendar account (functions/src/calendar/calendar_bot.ts):
/// an official chat that messages an hour before meetings and reminders.
const kCalendarUid = 'chitchat_calendar';

bool isCalendarAccount(String? uid) => uid == kCalendarUid;

/// Same id the functions give a direct chat (directChatId).
String calendarChatId(String uid) => 'd_${([uid, kCalendarUid]..sort()).join('_')}';

/// The next meeting or reminder, for the countdown in the chat list.
typedef CalendarNext = ({String title, DateTime at, bool live, bool meeting});

final calendarNextProvider = Provider<CalendarNext?>((ref) {
  final now = DateTime.now();
  final items = <CalendarNext>[
    for (final m in ref.watch(meetingsProvider).value ?? const <Meeting>[])
      if (!m.isPast(now)) (title: m.title, at: m.startsAt, live: m.isLive(now), meeting: true),
    for (final r in ref.watch(remindersProvider))
      if (r.at.isAfter(now)) (title: r.title, at: r.at, live: false, meeting: false),
  ]..sort((a, b) => a.at.compareTo(b.at));
  return items.firstOrNull;
});

/// Signed in: the calendar chat exists (and says hello the first time), and
/// this phone's reminders are on the server so the account can send them.
class CalendarChat {
  CalendarChat(this._ref);
  final Ref _ref;
  String? _openedFor;
  ProviderSubscription<String?>? _sub;

  void start() {
    _sub ??= _ref.listen<String?>(currentUidProvider, (_, uid) => _open(uid), fireImmediately: true);
  }

  Future<void> _open(String? uid) async {
    if (uid == null || _openedFor == uid) return;
    _openedFor = uid;
    try {
      await _ref.read(functionsApiProvider).openCalendarChat();
    } catch (e) {
      debugPrint('[calendar] openCalendarChat failed: $e');
      _openedFor = null;
    }
    await _uploadLocalReminders(uid);
  }

  /// Reminders made before they were kept on the server: send them once.
  Future<void> _uploadLocalReminders(String uid) async {
    final prefs = _ref.read(sharedPrefsProvider);
    final key = 'calendar_reminders_uploaded:$uid';
    if (prefs.getBool(key) ?? false) return;
    try {
      final repo = _ref.read(meetingRepositoryProvider);
      for (final r in repo.reminders()) {
        if (r.at.isAfter(DateTime.now())) await mirrorReminder(_ref.read(firestoreProvider), uid, r);
      }
      await prefs.setBool(key, true);
    } catch (e) {
      debugPrint('[calendar] reminder upload failed: $e');
    }
  }

  void dispose() => _sub?.close();
}

final calendarChatProvider = Provider<CalendarChat>((ref) {
  final c = CalendarChat(ref);
  ref.onDispose(c.dispose);
  return c;
});

/// users/{uid}/reminders/{id}: the calendarReminders function messages from it.
Future<void> mirrorReminder(FirebaseFirestore db, String uid, Reminder r) =>
    db.collection('users').doc(uid).collection('reminders').doc(r.id).set({
      'title': r.title,
      'note': r.note,
      'at': Timestamp.fromDate(r.at),
      // The job's first look: an hour before (60, 30, 15, 10, 5, 2 min, time up).
      'nextNoticeAt': Timestamp.fromDate(r.at.subtract(const Duration(hours: 1))),
      'noticesSent': <int>[],
      'createdAt': FieldValue.serverTimestamp(),
    });

Future<void> unmirrorReminder(FirebaseFirestore db, String uid, String id) =>
    db.collection('users').doc(uid).collection('reminders').doc(id).delete();
