/// How a meeting repeats: on these weekdays ([DateTime.monday] = 1 …
/// [DateTime.sunday] = 7) at the start's time, until [until] or until
/// stopped. The server (functions meetings/repeat.ts) puts each next meeting
/// on everyone's calendar a day ahead.
class RepeatRule {
  const RepeatRule({required this.days, this.until});

  final Set<int> days;

  /// Last day a meeting may fall on (the whole day counts), or null.
  final DateTime? until;

  static const everyDay = {1, 2, 3, 4, 5, 6, 7};
  static const weekdays = {1, 2, 3, 4, 5};

  RepeatRule copyWith({
    Set<int>? days,
    DateTime? until,
    bool clearUntil = false,
  }) => RepeatRule(
    days: days ?? this.days,
    until: clearUntil ? null : (until ?? this.until),
  );

  /// End of the [until] day, in ms (what the server compares starts with).
  int? get untilMs => until == null
      ? null
      : DateTime(
          until!.year,
          until!.month,
          until!.day,
          23,
          59,
          59,
        ).millisecondsSinceEpoch;

  /// The first meeting at or after [start], at [start]'s time of day, or null.
  DateTime? firstFrom(DateTime start) {
    for (var i = 0; i <= 7; i++) {
      final d = DateTime(
        start.year,
        start.month,
        start.day + i,
        start.hour,
        start.minute,
      );
      if (d.isBefore(start) || !days.contains(d.weekday)) continue;
      if (untilMs != null && d.millisecondsSinceEpoch > untilMs!) return null;
      return d;
    }
    return null;
  }

  /// The next few meetings from [start] (for the preview).
  List<DateTime> upcoming(DateTime start, {int count = 3}) {
    final out = <DateTime>[];
    var from = start;
    while (out.length < count) {
      final d = firstFrom(from);
      if (d == null) break;
      out.add(d);
      from = DateTime(d.year, d.month, d.day + 1, d.hour, d.minute);
    }
    return out;
  }
}

const _dayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// "Every Tuesday", "Every weekday", "Every Mon, Wed and Fri".
String repeatDaysLabel(Set<int> days) {
  final list = days.toList()..sort();
  final key = list.join();
  if (key == '1234567') return 'Every day';
  if (key == '12345') return 'Every weekday';
  if (key == '67') return 'Every weekend';
  if (list.length == 1) return 'Every ${_dayNames[list.first - 1]}';
  final short = [for (final d in list) _dayNames[d - 1].substring(0, 3)];
  return 'Every ${short.sublist(0, short.length - 1).join(', ')} and ${short.last}';
}
