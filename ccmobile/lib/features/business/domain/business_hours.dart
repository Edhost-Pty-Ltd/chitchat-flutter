import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../profile/domain/user_profile.dart';

/// Working-hours logic shared by the profile screens. Mirrors
/// functions/src/business/business.service.ts (isOutsideWorkingHours), so the
/// "Open now" label agrees with when the auto-reply fires.

bool _tzReady = false;

/// Loads the time zone database once (about 100 KB, in memory).
void ensureTimeZones() {
  if (_tzReady) return;
  tzdata.initializeTimeZones();
  _tzReady = true;
}

/// IANA zone names for the business profile picker, sorted.
List<String> timeZoneNames() {
  ensureTimeZones();
  return tz.timeZoneDatabase.locations.keys.toList()..sort();
}

/// "9:00 AM" / "09:00" -> minutes since midnight (functions toMinutes).
int? clockToMinutes(String t) {
  final ampm = RegExp(r'(\d{1,2}):(\d{2})\s*(AM|PM)', caseSensitive: false).firstMatch(t);
  if (ampm != null) {
    var h = int.parse(ampm.group(1)!);
    final m = int.parse(ampm.group(2)!);
    final pm = ampm.group(3)!.toUpperCase() == 'PM';
    if (pm && h < 12) h += 12;
    if (!pm && h == 12) h = 0;
    return h * 60 + m;
  }
  final h24 = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(t.trim());
  return h24 == null ? null : int.parse(h24.group(1)!) * 60 + int.parse(h24.group(2)!);
}

/// Minutes since midnight -> "9:00 AM" (the format RN stores).
String minutesToClock(int minutes) {
  final h = (minutes ~/ 60) % 24;
  final m = minutes % 60;
  final suffix = h >= 12 ? 'PM' : 'AM';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${m.toString().padLeft(2, '0')} $suffix';
}

/// The weekday name and minutes since midnight in [timeZone] (UTC if unknown).
({String day, int minutes}) zonedNow(String? timeZone, [DateTime? now]) {
  final instant = (now ?? DateTime.now()).toUtc();
  DateTime local = instant;
  if (timeZone != null && timeZone.isNotEmpty) {
    try {
      ensureTimeZones();
      local = tz.TZDateTime.from(instant, tz.getLocation(timeZone));
    } catch (_) {
      local = instant;
    }
  }
  return (day: weekdays[local.weekday - 1], minutes: local.hour * 60 + local.minute);
}

bool hasSchedule(Map<String, DayHours>? schedule) =>
    schedule != null && schedule.values.any((d) => !d.closed);

/// True while the business is inside today's working hours.
bool isOpenNow(BusinessInfo business, [DateTime? now]) {
  final schedule = business.workSchedule;
  if (!hasSchedule(schedule)) return false;
  final z = zonedNow(business.timezone, now);
  final today = schedule![z.day];
  if (today == null || today.closed) return false;
  final open = clockToMinutes(today.open);
  final close = clockToMinutes(today.close);
  if (open == null || close == null) return false;
  return z.minutes >= open && z.minutes < close;
}

/// "Today 8:00 AM – 5:00 PM", "Closed today" or "Hours not set".
String todayHoursLabel(BusinessInfo business, [DateTime? now]) {
  final schedule = business.workSchedule;
  if (!hasSchedule(schedule)) return 'Hours not set';
  final today = schedule![zonedNow(business.timezone, now).day];
  if (today == null || today.closed) return 'Closed today';
  return 'Today ${today.open} – ${today.close}';
}

/// Monday..Sunday rows for the opening-hours card.
List<({String day, String text, bool closed})> weeklyHours(Map<String, DayHours>? schedule) => [
      for (final day in weekdays)
        () {
          final d = schedule?[day];
          final closed = d == null || d.closed;
          return (day: day, text: closed ? 'Closed' : '${d.open} – ${d.close}', closed: closed);
        }(),
    ];

/// "Set for 5 days a week" (RN formatScheduleSummary) or "Not set".
String scheduleSummary(Map<String, DayHours>? schedule) {
  final open = schedule?.values.where((d) => !d.closed).length ?? 0;
  return open == 0 ? 'Not set' : 'Set for $open day${open == 1 ? '' : 's'} a week';
}
