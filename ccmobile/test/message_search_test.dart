import 'package:flutter_test/flutter_test.dart';
import 'package:chitchat/features/chats/data/message_search.dart';
import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/core/storage/local_db.dart';

ChatMessage msg(String id, String? text, {String chat = 'c1', int min = 0, MessageType type = MessageType.text, bool viewOnce = false, bool deleted = false, List<String> deletedFor = const []}) =>
    ChatMessage(
      id: id,
      chatId: chat,
      senderId: 'bob',
      type: type,
      text: text,
      createdAt: DateTime(2027, 1, 1, 10, min),
      viewOnce: viewOnce,
      deletedForEveryone: deleted,
      deletedFor: deletedFor,
    );

void main() {
  group('searchMessages', () {
    test('finds matches in any case, newest first', () {
      final hits = searchMessages([
        [msg('a', 'Hello world', min: 1), msg('b', 'nothing', min: 2), msg('c', 'say HELLO', min: 3)],
      ], 'hello', 'me');
      expect([for (final m in hits) m.id], ['c', 'a']);
    });

    test('a message in two sources is listed once, first copy wins', () {
      final live = msg('a', 'hello', min: 1);
      final kept = msg('a', 'hello (older copy)', min: 1);
      final hits = searchMessages([[live], [kept, msg('z', 'hello again', min: 5)]], 'hello', 'me');
      expect(hits.length, 2);
      expect(hits.firstWhere((m) => m.id == 'a').text, 'hello');
    });

    test('skips deleted, deleted for me, view once and empty queries', () {
      final list = [
        msg('a', 'hello', deleted: true),
        msg('b', 'hello', deletedFor: ['me']),
        msg('c', 'hello', viewOnce: true),
        msg('d', 'hello'),
      ];
      expect([for (final m in searchMessages([list], 'hello', 'me')) m.id], ['d']);
      expect(searchMessages([list], '  ', 'me'), isEmpty);
    });

    test('same id in different chats is not a duplicate', () {
      final hits = searchMessages([[msg('a', 'hi there', chat: 'c1'), msg('a', 'hi there', chat: 'c2')]], 'hi', 'me');
      expect(hits.length, 2);
    });

    test('limit keeps the newest', () {
      final hits = searchMessages([[for (var i = 0; i < 10; i++) msg('m$i', 'x', min: i)]], 'x', 'me', limit: 3);
      expect([for (final m in hits) m.id], ['m9', 'm8', 'm7']);
    });
  });

  group('snippetAround', () {
    test('short text stays whole', () => expect(snippetAround('hello there', 'there'), 'hello there'));

    test('a match far into a long text is shown with ellipses', () {
      final text = '${'word ' * 30}needle ${'tail ' * 30}';
      final s = snippetAround(text, 'needle');
      expect(s, contains('needle'));
      expect(s.startsWith('…'), isTrue);
      expect(s.endsWith('…'), isTrue);
      expect(s.length, lessThan(100));
    });

    test('line breaks become spaces', () => expect(snippetAround('a\n\nb', 'b'), 'a b'));
  });

  test('a phone without a cache finds nothing', () {
    expect(searchCachedMessages(LocalDb.disabled(), 'me', 'hello'), isEmpty);
  });
}
