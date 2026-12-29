import 'package:chitchat/core/data_saver/usage_meter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MemoryUsageStore store;
  var now = DateTime(2027, 3, 15, 10);

  UsageMeter make() => UsageMeter(store: store, clock: () => now, persistDelay: Duration.zero);

  setUp(() {
    store = MemoryUsageStore();
    now = DateTime(2027, 3, 15, 10);
  });

  test('counts bytes sent and received by kind', () {
    final m = make();
    m.recordSent(UsageKind.photo, 400000, chatId: 'c1');
    m.recordSent(UsageKind.video, 9000000, chatId: 'c1');
    m.recordReceived(UsageKind.photo, 250000, chatId: 'c2');
    final u = m.current;
    expect(u.sent(UsageKind.photo), 400000);
    expect(u.sent(UsageKind.video), 9000000);
    expect(u.received(UsageKind.photo), 250000);
    expect(u.totalSent, 9400000);
    expect(u.totalReceived, 250000);
    expect(u.totalUsed, 9650000);
    expect(u.mediaSent, 2);
    expect(u.mediaReceived, 1);
    expect(u.chats['c1']!.bytes, 9400000);
  });

  test('compression counts as saved data', () {
    final m = make();
    m.recordSent(UsageKind.photo, 300000, original: 3000000);
    m.recordSent(UsageKind.photo, 100, original: 100);
    expect(m.current.savedByCompression, 2700000);
  });

  test('a send that came out larger saves nothing', () {
    final m = make();
    m.recordSent(UsageKind.video, 5000000, original: 4000000);
    expect(m.current.savedByCompression, 0);
  });

  test('voice notes add minutes; messages add counts and chat totals', () {
    final m = make();
    m.recordSent(UsageKind.voice, 40000, chatId: 'c1', duration: const Duration(seconds: 90));
    m.recordMessageSent('c1', textBytes: 20);
    m.recordMessageSent('c1', textBytes: 5);
    m.recordMessageSent('c2');
    final u = m.current;
    expect(u.voiceNotes, const Duration(seconds: 90));
    expect(u.messagesSent, 3);
    expect(u.sent(UsageKind.message), 20 + 5 + 3 * UsageMeter.messageOverheadBytes);
    expect(u.topChats().first.key, 'c1');
    expect(u.topChats().first.value.messages, 2);
  });

  test('calls: minutes, video minutes, used and saved', () {
    final m = make();
    m.recordCall(duration: const Duration(minutes: 3), video: true, usedBytes: 10000000, savedBytes: 30000000);
    m.recordCall(duration: const Duration(minutes: 2), video: false, usedBytes: 500000, savedBytes: 0);
    m.recordCall(duration: Duration.zero, video: true, usedBytes: 1, savedBytes: 1);
    final u = m.current;
    expect(u.calls, const Duration(minutes: 5));
    expect(u.videoCalls, const Duration(minutes: 3));
    expect(u.used(UsageKind.call), 10500000);
    expect(u.savedByCalls, 30000000);
  });

  test('skipped downloads count as saved until they are fetched after all', () {
    final m = make();
    m.recordDownloadSkipped(2000000);
    m.recordDownloadSkipped(1000000);
    expect(m.current.savedBySkippedDownloads, 3000000);
    m.undoDownloadSkipped(2000000);
    expect(m.current.savedBySkippedDownloads, 1000000);
    m.undoDownloadSkipped(9000000);
    expect(m.current.savedBySkippedDownloads, 0);
    expect(m.current.totalSaved, 0);
  });

  test('months are kept apart and last month stays readable', () {
    final m = make();
    m.recordSent(UsageKind.photo, 1000);
    now = DateTime(2027, 4, 2);
    m.recordSent(UsageKind.photo, 50);
    expect(m.current.sent(UsageKind.photo), 50);
    expect(m.month(DateTime(2027, 3, 20)).sent(UsageKind.photo), 1000);
    expect(m.month(DateTime(2027, 2, 1)).totalUsed, 0);
  });

  test('numbers survive a restart', () async {
    final a = make();
    a.recordSent(UsageKind.document, 777, chatId: 'c9');
    a.recordMessageSent('c9', textBytes: 10);
    await a.flush();
    final b = make();
    expect(b.current.sent(UsageKind.document), 777);
    expect(b.current.messagesSent, 1);
    expect(b.current.chats['c9']!.messages, 1);
  });

  test('a damaged saved month starts empty instead of crashing', () {
    store.map['usage_v1_2027-03'] = '{not json';
    expect(make().current.totalUsed, 0);
  });

  test('months older than six are removed', () {
    store.map['usage_v1_2026-01'] = '{}';
    store.map['usage_v1_2027-02'] = '{}';
    make();
    expect(store.map.containsKey('usage_v1_2026-01'), isFalse);
    expect(store.map.containsKey('usage_v1_2027-02'), isTrue);
  });

  group('incoming messages', () {
    final t0 = DateTime(2027, 3, 15, 10).millisecondsSinceEpoch;

    test('only messages newer than the meter, from others, are counted once', () {
      final m = make();
      final msgs = [
        IncomingMessage(senderId: 'them', createdAtMs: t0 - 5000, textBytes: 10), // before the meter started
        IncomingMessage(senderId: 'them', createdAtMs: t0 + 1000, textBytes: 10),
        IncomingMessage(senderId: 'me', createdAtMs: t0 + 2000, textBytes: 10), // mine
        IncomingMessage(senderId: 'them', createdAtMs: t0 + 3000, textBytes: 30),
        const IncomingMessage(senderId: 'them', createdAtMs: null), // not stamped yet
      ];
      m.observeIncoming('c1', 'me', msgs);
      expect(m.current.messagesReceived, 2);
      expect(m.current.received(UsageKind.message), 10 + 30 + 2 * UsageMeter.messageOverheadBytes);
      // The same list again (reopening the chat) adds nothing.
      m.observeIncoming('c1', 'me', msgs);
      expect(m.current.messagesReceived, 2);
      // One new message does.
      m.observeIncoming('c1', 'me', [...msgs, IncomingMessage(senderId: 'them', createdAtMs: t0 + 4000)]);
      expect(m.current.messagesReceived, 3);
      expect(m.current.chats['c1']!.messages, 3);
    });

    test('the mark survives a restart, so a reopened chat is not counted twice', () async {
      final a = make();
      final msgs = [IncomingMessage(senderId: 'them', createdAtMs: t0 + 1000)];
      a.observeIncoming('c1', 'me', msgs);
      await a.flush();
      final b = make();
      b.observeIncoming('c1', 'me', msgs);
      expect(b.current.messagesReceived, 1);
    });

    test('each chat has its own mark', () {
      final m = make();
      m.observeIncoming('c1', 'me', [IncomingMessage(senderId: 'a', createdAtMs: t0 + 9000)]);
      m.observeIncoming('c2', 'me', [IncomingMessage(senderId: 'b', createdAtMs: t0 + 1000)]);
      expect(m.current.messagesReceived, 2);
    });
  });

  test('top chats are busiest first and limited', () {
    final m = make();
    for (var i = 0; i < 7; i++) {
      for (var j = 0; j <= i; j++) {
        m.recordMessageSent('chat$i');
      }
    }
    final top = m.current.topChats(limit: 3);
    expect(top.map((e) => e.key), ['chat6', 'chat5', 'chat4']);
  });

  test('forgetting a chat removes its row only', () {
    final m = make();
    m.recordMessageSent('a');
    m.recordMessageSent('b');
    m.forgetChat('a');
    expect(m.current.chats.containsKey('a'), isFalse);
    expect(m.current.chats.containsKey('b'), isTrue);
  });

  group('kind from a storage path', () {
    test('voice folder wins', () => expect(UsageKind.fromPath('chats/c/voice/x.m4a'), UsageKind.voice));
    test('photo', () => expect(UsageKind.fromPath('chats/c/media/x.JPG'), UsageKind.photo));
    test('video', () => expect(UsageKind.fromPath('chats/c/media/x.mp4'), UsageKind.video));
    test('document', () => expect(UsageKind.fromPath('chats/c/media/x.pdf'), UsageKind.document));
    test('mime beats the extension', () => expect(UsageKind.fromPath('chats/c/media/x.bin', mime: 'video/mp4'), UsageKind.video));
    test('chat id', () {
      expect(chatIdOfStoragePath('chats/abc_def/media/x.jpg'), 'abc_def');
      expect(chatIdOfStoragePath('avatars/u1/x.jpg'), isNull);
    });
  });
}
