import 'package:chitchat/features/calendar/data/repeat_rule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 1 June 2026 is a Monday.
  final mon830 = DateTime(2026, 6, 1, 8, 30);

  test('every Tuesday starts on the next Tuesday at the same time', () {
    const r = RepeatRule(days: {DateTime.tuesday});
    expect(r.firstFrom(mon830), DateTime(2026, 6, 2, 8, 30));
    expect(r.upcoming(mon830), [DateTime(2026, 6, 2, 8, 30), DateTime(2026, 6, 9, 8, 30), DateTime(2026, 6, 16, 8, 30)]);
  });

  test('weekdays skip the weekend', () {
    const r = RepeatRule(days: RepeatRule.weekdays);
    expect(r.upcoming(DateTime(2026, 6, 5, 8, 30), count: 2), [DateTime(2026, 6, 5, 8, 30), DateTime(2026, 6, 8, 8, 30)]);
  });

  test('end date stops the series', () {
    final r = RepeatRule(days: {DateTime.tuesday}, until: DateTime(2026, 6, 9));
    expect(r.upcoming(mon830, count: 5), [DateTime(2026, 6, 2, 8, 30), DateTime(2026, 6, 9, 8, 30)]);
    expect(RepeatRule(days: {DateTime.friday}, until: DateTime(2026, 6, 2)).firstFrom(mon830), isNull);
  });

  test('labels', () {
    expect(repeatDaysLabel(RepeatRule.everyDay), 'Every day');
    expect(repeatDaysLabel(RepeatRule.weekdays), 'Every weekday');
    expect(repeatDaysLabel({2}), 'Every Tuesday');
    expect(repeatDaysLabel({5, 1, 3}), 'Every Mon, Wed and Fri');
  });
}
