import 'package:chitchat/features/calendar/data/meeting_repository.dart';
import 'package:flutter_test/flutter_test.dart';

Meeting _meeting({String status = 'scheduled', bool guests = false, String? code}) => Meeting(
      id: 'abc123XYZ',
      title: 'Client presentation prep',
      organizerId: 'olivia',
      participants: const ['olivia', 'ian'],
      startsAt: DateTime(2030, 1, 1, 15),
      endsAt: DateTime(2030, 1, 1, 16),
      status: status,
      guestAccess: guests,
      accessCode: code,
      hosts: const ['olivia', 'ian'],
    );

void main() {
  test('invitation links point at the web meeting app', () {
    expect(meetingWebUrl('abc123XYZ'), 'https://chitchat-meetings.netlify.app/meeting/abc123XYZ');
    expect(_meeting().invitation, 'Client presentation prep\nhttps://chitchat-meetings.netlify.app/meeting/abc123XYZ');
  });

  test('the access code is only shared when guests are allowed', () {
    expect(_meeting(code: 'ABCD2345').invitation, isNot(contains('ABCD')));
    expect(_meeting(guests: true, code: 'ABCD2345').invitation, endsWith('Access code: ABCD-2345'));
  });

  test('cancelled and expired meetings are over; hosts include chosen hosts', () {
    for (final s in ['ended', 'cancelled', 'expired']) {
      expect(_meeting(status: s).ended, isTrue, reason: s);
    }
    expect(_meeting(status: 'active').ended, isFalse);
    expect(_meeting().isHost('ian'), isTrue);
    expect(_meeting().isHost('someone'), isFalse);
  });
}
