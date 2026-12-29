import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chitchat/core/storage/local_db.dart';
import 'package:chitchat/core/storage/media_service.dart';
import 'package:chitchat/features/chats/data/chat_archive.dart';
import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/features/chats/domain/disappearing.dart';

ChatMessage msg(String id, {DateTime? expiresAt}) => ChatMessage(
      id: id,
      chatId: 'c1',
      senderId: 'alice',
      type: MessageType.text,
      text: id,
      createdAt: DateTime(2027, 1, 1, 10),
      expiresAt: expiresAt,
    );

/// An in-memory stand-in for the SQLite cache.
class _MemDb extends Fake implements LocalDb {
  final docs = <String, Map<String, dynamic>>{};
  final kv = <String, String>{};

  String _k(String owner, String coll, String id) => '$owner|$coll|$id';

  @override
  ({String value, int savedAt})? kvGet(String key) => kv.containsKey(key) ? (value: kv[key]!, savedAt: 0) : null;
  @override
  void kvSet(String key, String value) => kv[key] = value;
  @override
  void putAll(String owner, String coll, List<({String id, Map<String, dynamic> data, int sort})> rows) {
    for (final r in rows) {
      docs[_k(owner, coll, r.id)] = r.data;
    }
  }

  @override
  void remove(String owner, String coll, String id) => docs.remove(_k(owner, coll, id));
  @override
  CachedDoc? get(String owner, String coll, String id) {
    final d = docs[_k(owner, coll, id)];
    return d == null ? null : CachedDoc(id, d, 0);
  }

  @override
  List<CachedDoc> listBefore(String owner, String coll, int before, {int limit = 50}) => [
        for (final e in docs.entries)
          if (e.key.startsWith('$owner|$coll|')) CachedDoc(e.key.split('|').last, e.value, 0),
      ];
}

class _Snap extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _Snap(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;
  @override
  Map<String, dynamic>? data() => _data;
  @override
  SnapshotMetadata get metadata => _Meta();
}

class _Meta extends Fake implements SnapshotMetadata {
  @override
  bool get hasPendingWrites => false;
}

class _Fs extends Fake implements FirebaseFirestore {}

class _Media extends Fake implements MediaService {}

void main() {
  group('labels and expiry', () {
    test('timer labels', () {
      expect(kDisappearChoices, [0, 3600, 21600, 86400]);
      expect(disappearLabel(0), 'Off');
      expect(disappearLabel(3600), '1 hour');
      expect(disappearLabel(21600), '6 hours');
      expect(disappearLabel(86400), '24 hours');
      expect(disappearShort(86400), '24h');
    });

    test('a message is expired once its time has passed; one without expiresAt never is', () {
      final now = DateTime(2027, 1, 1, 12);
      expect(isExpired(msg('a'), now), isFalse);
      expect(isExpired(msg('b', expiresAt: now.add(const Duration(minutes: 1))), now), isFalse);
      expect(isExpired(msg('c', expiresAt: now), now), isTrue);
      expect(isExpired(msg('d', expiresAt: now.subtract(const Duration(hours: 1))), now), isTrue);
    });

    test('"disappears in" label', () {
      final now = DateTime(2027, 1, 1, 12);
      expect(expiresInLabel(msg('a'), now), isNull);
      expect(expiresInLabel(msg('a', expiresAt: now.add(const Duration(hours: 3, minutes: 5))), now), 'Disappears in 3 h');
      expect(expiresInLabel(msg('a', expiresAt: now.add(const Duration(minutes: 12))), now), 'Disappears in 12 min');
    });

    test('ChatInfo and ChatMessage read the new fields', () {
      final info = ChatInfo.fromMap('c1', {'type': 'group', 'disappearAfterSec': 86400});
      expect(info.disappearAfterSec, 86400);
      expect(ChatInfo.fromMap('c2', {'type': 'direct'}).disappearAfterSec, 0);
      final m = ChatMessage.fromMap('c1', 'm1', {'senderId': 'a', 'type': 'text', 'expiresAt': Timestamp.fromMillisecondsSinceEpoch(1000)});
      expect(m.expiresAt, DateTime.fromMillisecondsSinceEpoch(1000));
    });
  });

  group('hideExpired', () {
    test('drops expired messages on arrival and again when the next one expires', () async {
      final source = StreamController<List<ChatMessage>>();
      final out = <List<String>>[];
      final sub = hideExpired(source.stream).listen((l) => out.add([for (final m in l) m.id]));
      final soon = DateTime.now().add(const Duration(milliseconds: 300));
      source.add([
        msg('gone', expiresAt: DateTime.now().subtract(const Duration(seconds: 1))),
        msg('soon', expiresAt: soon),
        msg('stays'),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(out.last, ['soon', 'stays']);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(out.last, ['stays']);
      await sub.cancel();
      await source.close();
    });

    test('passes errors through and closes with the source', () async {
      final source = StreamController<List<ChatMessage>>();
      final errors = <Object>[];
      var done = false;
      hideExpired(source.stream).listen((_) {}, onError: errors.add, onDone: () => done = true);
      source.addError('boom');
      await source.close();
      await Future<void>.delayed(Duration.zero);
      expect(errors, ['boom']);
      expect(done, isTrue);
    });
  });

  group('Keep chats on this phone', () {
    ChatArchive archive(_MemDb db) {
      db.kvSet('keepChats:u1', '1');
      return ChatArchive(db, _Fs(), _Media());
    }

    Map<String, dynamic> row(String id, {Object? expiresAt}) => {
          'senderId': 'bob',
          'type': 'text',
          'text': id,
          'createdAt': Timestamp.fromMillisecondsSinceEpoch(5000),
          'expiresAt': ?expiresAt,
        };

    test('saves ordinary messages', () {
      final db = _MemDb();
      archive(db).record('u1', 'c1', [_Snap('plain', row('plain'))]);
      expect(db.get('u1', ChatArchive.coll('c1'), 'plain'), isNotNull);
    });

    test('never saves a message with an expiresAt, and removes one saved before it was stamped', () {
      final db = _MemDb();
      final a = archive(db);
      a.record('u1', 'c1', [_Snap('m1', row('m1'))]);
      expect(db.get('u1', ChatArchive.coll('c1'), 'm1'), isNotNull);
      // The server stamps it a moment after it arrived: the next snapshot has expiresAt.
      a.record('u1', 'c1', [_Snap('m1', row('m1', expiresAt: Timestamp.fromMillisecondsSinceEpoch(99000)))]);
      expect(db.get('u1', ChatArchive.coll('c1'), 'm1'), isNull);
    });

    test('saves nothing from a chat whose timer is on', () {
      final db = _MemDb();
      db.docs['u1|chat|c1'] = {'disappearAfterSec': 3600};
      final a = archive(db);
      expect(a.chatHasTimer('u1', 'c1'), isTrue);
      a.record('u1', 'c1', [_Snap('fresh', row('fresh'))]);
      expect(db.get('u1', ChatArchive.coll('c1'), 'fresh'), isNull);
    });

    test('older() drops and deletes saved messages that carry an expiresAt', () {
      final db = _MemDb();
      final a = archive(db);
      db.putAll('u1', ChatArchive.coll('c1'), [
        (id: 'keep', data: {'senderId': 'bob', 'type': 'text', 'text': 'k'}, sort: 1),
        (id: 'stale', data: {'senderId': 'bob', 'type': 'text', 'text': 's', 'expiresAt': 1000}, sort: 2),
      ]);
      final list = a.older('u1', 'c1', DateTime(2030), limit: 10);
      expect(list.map((m) => m.id), ['keep']);
      expect(db.get('u1', ChatArchive.coll('c1'), 'stale'), isNull);
    });
  });
}
