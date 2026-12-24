import 'package:flutter_test/flutter_test.dart';
import 'package:chitchat/features/calls/domain/call_models.dart';
import 'package:chitchat/features/calls/providers/call_controller.dart';
import 'package:chitchat/features/calls/screens/call_screen.dart' show callStatusLabel;
import 'package:chitchat/features/chats/data/presence_service.dart';
import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/features/chats/domain/message_status.dart';

void main() {
  final t = DateTime(2026, 1, 1, 14, 30);

  group('message ticks', () {
    MessageDeliveryState raw({bool pending = false, bool server = true, Map<String, Object?> d = const {}, Map<String, Object?> r = const {}, List<String> others = const ['bob']}) =>
        rawStatus(pending: pending, acceptedByServer: server, others: others, deliveredTo: d, readBy: r);

    test('pending until the server accepts it, then one tick', () {
      expect(raw(pending: true), MessageDeliveryState.sending);
      expect(raw(server: false), MessageDeliveryState.sending);
      expect(raw(), MessageDeliveryState.sent);
    });
    test('two grey only when the recipient device acknowledged it', () {
      expect(raw(d: {'bob': t}), MessageDeliveryState.delivered);
    });
    test('blue when read; a read without a delivered write still counts', () {
      expect(raw(d: {'bob': t}, r: {'bob': t}), MessageDeliveryState.read);
      expect(raw(r: {'bob': t}), MessageDeliveryState.read);
    });
    test('groups: every member, not just one', () {
      final others = ['bob', 'carol'];
      expect(raw(others: others, d: {'bob': t}), MessageDeliveryState.sent);
      expect(raw(others: others, d: {'bob': t, 'carol': t}, r: {'bob': t}), MessageDeliveryState.delivered);
      expect(raw(others: others, r: {'bob': t, 'carol': t}), MessageDeliveryState.read);
    });
    test('never moves backwards', () {
      expect(laterStatus(MessageDeliveryState.read, MessageDeliveryState.delivered), MessageDeliveryState.read);
      expect(laterStatus(MessageDeliveryState.sent, MessageDeliveryState.delivered), MessageDeliveryState.delivered);
    });
    test('my read receipts off: no blue in one-to-one chats, groups unchanged', () {
      expect(visibleStatus(MessageDeliveryState.read, group: false, myReadReceipts: false), MessageDeliveryState.delivered);
      expect(visibleStatus(MessageDeliveryState.read, group: true, myReadReceipts: false), MessageDeliveryState.read);
      expect(visibleStatus(MessageDeliveryState.read, group: false, myReadReceipts: true), MessageDeliveryState.read);
    });
    test('the chat list uses the same states (and only for the last message)', () {
      expect(parseStatus(null), MessageDeliveryState.sent);
      expect(parseStatus('delivered'), MessageDeliveryState.delivered);
      expect(parseStatus('read'), MessageDeliveryState.read);
    });
  });

  group('presence', () {
    const now = 1000000000;
    test('online only with a fresh heartbeat', () {
      expect(Presence.isOnline(flag: true, hb: now - 30000, serverNow: now), isTrue);
      expect(Presence.isOnline(flag: true, hb: now - 200000, serverNow: now), isFalse);
      expect(Presence.isOnline(flag: false, hb: now, serverNow: now), isFalse);
      // Old app versions send no heartbeat.
      expect(Presence.isOnline(flag: true, serverNow: now), isTrue);
    });
  });

  group('call status', () {
    CallSession s({
      CallPhase phase = CallPhase.ringing,
      bool outgoing = true,
      bool signaling = false,
      bool reached = false,
      bool reconnecting = false,
      CallEndReason? reason,
      DateTime? connectedAt,
    }) =>
        CallSession(
          callId: 'c',
          room: 'r',
          type: CallType.audio,
          isOutgoing: outgoing,
          otherUid: 'bob',
          otherName: 'Bob',
          phase: phase,
          signaling: signaling,
          reached: reached,
          reconnecting: reconnecting,
          endReason: reason,
          connectedAt: connectedAt,
        );
    test('Connecting, Calling until their phone has it, then Ringing', () {
      expect(callStatusLabel(s(signaling: true), t), 'Connecting...');
      expect(callStatusLabel(s(), t), 'Calling...');
      expect(callStatusLabel(s(reached: true), t), 'Ringing...');
      expect(callStatusLabel(s(outgoing: false), t), 'Incoming call');
    });
    test('connected: running duration; drop: Reconnecting', () {
      final at = t.subtract(const Duration(minutes: 1, seconds: 5));
      expect(callStatusLabel(s(phase: CallPhase.connected, connectedAt: at), t), '01:05');
      expect(callStatusLabel(s(phase: CallPhase.connected, connectedAt: at, reconnecting: true), t), 'Reconnecting...');
    });
    test('endings', () {
      expect(callStatusLabel(s(phase: CallPhase.ended, reason: CallEndReason.rejected), t), 'Call declined');
      expect(callStatusLabel(s(phase: CallPhase.ended, reason: CallEndReason.missed, reached: true), t), 'No answer');
      expect(callStatusLabel(s(phase: CallPhase.ended, reason: CallEndReason.missed), t), 'User unavailable');
      expect(callStatusLabel(s(phase: CallPhase.ended, reason: CallEndReason.hangup), t), 'Call cancelled');
      expect(callStatusLabel(s(phase: CallPhase.ended, reason: CallEndReason.hangup, connectedAt: t), t), 'Call ended');
      expect(callStatusLabel(s(phase: CallPhase.ended, reason: CallEndReason.busy), t), 'Bob is on another call');
    });
  });
}
