import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/data_saver/usage_meter.dart';
import '../../../app/brand_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/media/video_edit.dart';
import '../../../core/storage/cached_stream.dart';
import '../../../core/storage/local_db.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/utils/content_filter.dart';
import '../../../core/utils/firestore_parsing.dart';
import '../domain/chat_models.dart';
import '../domain/poll_results.dart';
import 'chat_archive.dart';
import '../../../core/storage/chat_media_cache.dart';
import 'live_location.dart' show TripDestination;

/// Everything a chat screen does with Firestore. Messages are written by the
/// client (rules enforce shape and ownership) so they work offline; the
/// onMessageCreated function does previews, unread counts and push.
class ChatRepository {
  ChatRepository(
    this._db,
    this._storage,
    this._media,
    this._api,
    this._filter, {
    LocalDb? local,
    this._owner,
    this._archive,
  }) : _local = local ?? LocalDb.disabled();
  final ChatArchive? _archive;
  final FirebaseFirestore _db;
  final LocalDb _local;
  final String? _owner;
  final FirebaseStorage _storage;
  final MediaService _media;
  final FunctionsApi _api;
  final bool _filter;

  CollectionReference<Map<String, dynamic>> _messages(String chatId) =>
      _db.collection('chats').doc(chatId).collection('messages');

  /// Hidden group messages: only their audience can read them (rules).
  CollectionReference<Map<String, dynamic>> _hidden(String chatId) =>
      _db.collection('chats').doc(chatId).collection('hidden');

  /// Ids of hidden messages seen so far, so the actions on a message id
  /// (react, edit, delete, receipts) go to the right collection.
  static final _hiddenIds = <String>{};

  DocumentReference<Map<String, dynamic>> _msg(String chatId, String id) =>
      _hiddenIds.contains(id) ? _hidden(chatId).doc(id) : _messages(chatId).doc(id);

  /// The hidden messages of a group that I am in the audience of, newest first.
  Stream<List<ChatMessage>> watchHidden(String chatId, String uid, {required int limit}) => _hidden(chatId)
      .where('audience', arrayContains: uid)
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots(includeMetadataChanges: true)
      .map((q) {
        final list = [for (final d in q.docs) ChatMessage.fromDoc(chatId, d)];
        _hiddenIds.addAll(list.map((m) => m.id));
        return list;
      });

  /// Sender id of anonymous group messages (the real one stays on the server).
  static const anonymousId = 'anonymous';
  static final _myAnonymous = <String, DateTime>{};

  /// One of my own anonymous messages, for its first [anonymousMineFor]
  /// (remembered on this phone only, so it shows on my side of the chat).
  bool isMyAnonymous(String messageId) => myAnonymousSentAt(messageId) != null;

  /// Post in a group without my name, photo or number.
  Future<void> sendAnonymous(String chatId, String text, {ChatMessage? replyTo}) async {
    try {
      final id = await _api.sendAnonymousMessage(chatId, _clean(text.trim()), replyTo: _reply(replyTo));
      _rememberAnonymous(id);
    } catch (e) {
      fail(e);
    }
  }

  /// How long this phone shows an anonymous message as mine. After that it
  /// looks like everyone else's ("Anonymous"), so a stolen or borrowed phone
  /// does not give away who wrote it.
  static const anonymousMineFor = Duration(minutes: 10);

  void _rememberAnonymous(String id) {
    _myAnonymous[id] = DateTime.now();
    final owner = _owner;
    if (owner != null) _local.kvSet('anonMine:$owner:$id', '${DateTime.now().millisecondsSinceEpoch}');
  }

  /// When I sent my anonymous message [messageId], while it still counts as
  /// mine on this phone (null after [anonymousMineFor], or not mine).
  DateTime? myAnonymousSentAt(String messageId) {
    var at = _myAnonymous[messageId];
    final owner = _owner;
    if (at == null && owner != null) {
      final ms = int.tryParse(_local.kvGet('anonMine:$owner:$messageId')?.value ?? '');
      if (ms != null) at = _myAnonymous[messageId] = DateTime.fromMillisecondsSinceEpoch(ms);
    }
    if (at == null) return null;
    if (DateTime.now().difference(at) >= anonymousMineFor) {
      _myAnonymous.remove(messageId);
      if (owner != null) _local.kvRemove('anonMine:$owner:$messageId');
      return null;
    }
    return at;
  }

  /// A text only [audience] (the sender included) receives. A reply to a
  /// hidden message goes to the same people ([replyTo]'s audience).
  Future<void> sendHidden(
    String chatId,
    String senderId,
    String text, {
    required List<String> audience,
    ChatMessage? replyTo,
    List<String>? mentions,
  }) {
    final id = _hidden(chatId).doc().id;
    _hiddenIds.add(id);
    final people = {...audience, senderId}.toList();
    return _hidden(chatId).doc(id).set({
      ..._base(senderId, MessageType.text),
      'text': _clean(text.trim()),
      'replyTo': ?_reply(replyTo),
      'audience': people,
      // Only people who get it can be mentioned in it.
      if (mentions != null && mentions.where(people.contains).isNotEmpty)
        'mentions': mentions.where(people.contains).toList(),
    });
  }
  DocumentReference<Map<String, dynamic>> _inbox(String uid, String chatId) =>
      _db.collection('users').doc(uid).collection('inbox').doc(chatId);

  // ── Reads ──
  // Cache-first (core/storage/cached_stream.dart): the last copy paints at
  // once and offline; the live listener then brings it up to date.
  static int _ms(Object? v) => v is Timestamp ? v.millisecondsSinceEpoch : 0;

  Stream<List<InboxEntry>> watchInbox(String uid) => cachedQuery(
    db: _local,
    owner: uid,
    coll: 'inbox',
    query: _db
        .collection('users')
        .doc(uid)
        .collection('inbox')
        .where('hidden', isEqualTo: false)
        .orderBy('updatedAt', descending: true)
        .limit(500),
    decode: InboxEntry.fromMap,
    sortKey: (m) => _ms(m['updatedAt']),
  );

  Stream<InboxEntry?> watchInboxEntry(String uid, String chatId) => _inbox(
    uid,
    chatId,
  ).snapshots().map((s) => s.exists ? InboxEntry.fromDoc(s) : null);

  Stream<ChatInfo?> watchChat(String chatId) {
    final ref = _db.collection('chats').doc(chatId);
    final owner = _owner;
    if (owner == null) {
      return ref.snapshots().map((s) => s.exists ? ChatInfo.fromDoc(s) : null);
    }
    return cachedDoc(
      db: _local,
      owner: owner,
      coll: 'chat',
      ref: ref,
      decode: ChatInfo.fromMap,
    );
  }

  /// The chat doc once: the device copy when there is one, else one read.
  Future<ChatInfo?> getChat(String chatId) async {
    final owner = _owner;
    final cached = owner == null ? null : _local.get(owner, 'chat', chatId);
    if (cached != null) return ChatInfo.fromMap(chatId, cached.data);
    final s = await _db.collection('chats').doc(chatId).get();
    if (!s.exists) return null;
    if (owner != null && !s.metadata.isFromCache) {
      _local.put(owner, 'chat', chatId, jsonSafeMap(s.data()!));
    }
    return ChatInfo.fromDoc(s);
  }

  /// Messages kept on the device per chat (the first page).
  static const cachedMessages = 50;

  /// Newest first. `limit` grows as the user scrolls up; only the first page
  /// comes from (and goes to) SQLite, older pages from Firestore's own cache.
  Stream<List<ChatMessage>> watchMessages(String chatId, {required int limit}) {
    final query = _messages(chatId)
        .orderBy('createdAt', descending: true)
        .limit(limit);
    final owner = _owner;
    // Chats kept on this phone: every server answer is saved too.
    final archive = _archive;
    void keep(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
      if (owner != null && archive != null) archive.record(owner, chatId, docs);
    }
    if (owner == null || limit > cachedMessages) {
      return query
          .snapshots(includeMetadataChanges: true)
          .map(
            (q) {
              if (!q.metadata.isFromCache) keep(q.docs);
              return q.docs.map((d) => ChatMessage.fromDoc(chatId, d)).toList();
            },
          );
    }
    return cachedQuery(
      db: _local,
      owner: owner,
      coll: 'msg:$chatId',
      query: query,
      decode: (id, m, {pending = false}) =>
          ChatMessage.fromMap(chatId, id, m, pending: pending),
      sortKey: (m) => _ms(m['createdAt']),
      cacheLimit: cachedMessages,
      includeMetadataChanges: true,
      onServer: keep,
    );
  }

  /// The [limit] messages sent after [after], oldest first (voice-note
  /// auto-play looks for the notes that follow the one playing).
  Future<List<ChatMessage>> messagesAfter(String chatId, DateTime after, {int limit = 15}) async {
    final q = await _messages(chatId)
        .orderBy('createdAt')
        .startAfter([Timestamp.fromDate(after)])
        .limit(limit)
        .get();
    return q.docs.map((d) => ChatMessage.fromDoc(chatId, d)).toList();
  }

  Future<List<ChatMessage>> mediaMessages(String chatId) async {
    final q = await _messages(chatId)
        .where('type', whereIn: ['image', 'video', 'file', 'voice'])
        .orderBy('createdAt', descending: true)
        .limit(200)
        .get();
    return q.docs
        .map((d) => ChatMessage.fromDoc(chatId, d))
        .where((m) => !m.deletedForEveryone && m.media != null && !m.viewOnce)
        .toList();
  }

  // ── Sending ──
  String newMessageId(String chatId) => _messages(chatId).doc().id;

  Map<String, dynamic> _base(String senderId, MessageType type) => {
    'senderId': senderId,
    'type': type.name,
    'createdAt': FieldValue.serverTimestamp(),
    'deliveredTo': <String, dynamic>{},
    'readBy': <String, dynamic>{},
    'reactions': <String, dynamic>{},
  };

  String _clean(String text) => _filter ? filterContent(text).text : text;

  Map<String, dynamic>? _reply(ChatMessage? replyTo) => replyTo == null
      ? null
      : {
          'messageId': replyTo.id,
          'senderId': replyTo.senderId,
          'type': replyTo.type.name,
          'text': (replyTo.text ?? '').length > 200
              ? replyTo.text!.substring(0, 200)
              : replyTo.text,
        };

  /// Write is queued locally when offline and synced later (pending ticks).
  Future<void> sendText(
    String chatId,
    String senderId,
    String text, {
    ChatMessage? replyTo,
    List<String>? mentions,
    String? messageId,
  }) {
    final id = messageId ?? newMessageId(chatId);
    UsageMeter.instance.recordMessageSent(chatId, textBytes: utf8.encode(text).length);
    return _messages(chatId).doc(id).set({
      ..._base(senderId, MessageType.text),
      'text': _clean(text.trim()),
      'replyTo': ?_reply(replyTo),
      if (mentions != null && mentions.isNotEmpty) 'mentions': mentions,
    });
  }

  Future<void> sendMedia(
    String chatId,
    String senderId, {
    required File file,
    required MessageType type,
    String? caption,
    String? fileName,
    int? durationMs,
    List<double>? waveform,
    ChatMessage? replyTo,
    Map<String, dynamic>? statusReply,
    void Function(double)? onProgress,
    String? messageId,
    bool viewOnce = false,
    String? albumId,
    List<String>? audience,
    bool anonymous = false,
    bool? hd,
  }) async {
    final folder = switch (type) {
      MessageType.voice => 'chats/$chatId/voice',
      _ => 'chats/$chatId/media',
    };
    final limit = type == MessageType.voice
        ? MediaLimits.voiceBytes
        : MediaLimits.chatMediaBytes;
    // Photos and videos are made smaller first (Settings > Storage and data;
    // [hd] is the HD tap on this send). The size difference counts as saved.
    final originalSize = await file.length();
    final toUpload = switch (type) {
      MessageType.image => await _media.compressPhoto(file, hd: hd),
      MessageType.video => await _media.compressVideo(file, hd: hd),
      _ => file,
    };
    String? thumbPath;
    // A view-once video has no poster frame: nothing shows before it is opened.
    if (type == MessageType.video && VideoEdit.supported && !viewOnce) {
      thumbPath = await _videoThumb(toUpload, folder);
    }
    final uploaded = await _media.upload(
      toUpload,
      folder: folder,
      maxBytes: limit,
      fileName: fileName,
      onProgress: onProgress,
    );
    UsageMeter.instance.recordSent(
      switch (type) {
        MessageType.image => UsageKind.photo,
        MessageType.video => UsageKind.video,
        MessageType.voice => UsageKind.voice,
        _ => UsageKind.document,
      },
      uploaded.size,
      chatId: chatId,
      original: toUpload == file ? null : originalSize,
      duration: durationMs == null ? null : Duration(milliseconds: durationMs),
    );
    // My own video stays on this phone: I never download it.
    if (type == MessageType.video && !viewOnce) {
      unawaited(ChatMediaCache.instance.seed(uploaded.path, toUpload));
    }
    final mediaMap = MediaInfo(
      path: uploaded.path,
      thumbPath: thumbPath,
      fileName: fileName,
      size: uploaded.size,
      mimeType: uploaded.mimeType,
      durationMs: durationMs,
      waveform: waveform ?? const [],
    ).toMap();
    final text = caption == null || caption.trim().isEmpty ? null : _clean(caption.trim());
    // Group send modes: without my name, or only for some members.
    if (anonymous) {
      try {
        final id = await _api.sendAnonymousMessage(chatId, text ?? '', replyTo: _reply(replyTo), type: type.name, media: mediaMap);
        _rememberAnonymous(id);
      } catch (e) {
        fail(e);
      }
      return;
    }
    if (audience != null) {
      final id = _hidden(chatId).doc().id;
      _hiddenIds.add(id);
      await _hidden(chatId).doc(id).set({
        ..._base(senderId, type),
        'text': text,
        'media': mediaMap,
        'replyTo': ?_reply(replyTo),
        'albumId': ?albumId,
        'audience': {...audience, senderId}.toList(),
      });
      return;
    }
    final id = messageId ?? newMessageId(chatId);
    await _messages(chatId).doc(id).set({
      ..._base(senderId, type),
      'text': caption == null || caption.trim().isEmpty
          ? null
          : _clean(caption.trim()),
      'media': MediaInfo(
        path: uploaded.path,
        thumbPath: thumbPath,
        fileName: fileName,
        size: uploaded.size,
        mimeType: uploaded.mimeType,
        durationMs: durationMs,
        waveform: waveform ?? const [],
      ).toMap(),
      'replyTo': ?_reply(replyTo),
      'statusReply': ?statusReply,
      if (viewOnce) 'viewOnce': true,
      'albumId': ?albumId,
    });
  }

  /// I played a view-once voice note: it cannot be played again (rules).
  Future<void> markOpened(String chatId, String messageId, String uid) =>
      _messages(chatId).doc(messageId).update({'openedBy.$uid': FieldValue.serverTimestamp()});

  /// Poster frame for a video message, uploaded next to it so the bubble can
  /// show a thumbnail instead of a black tile.
  Future<String?> _videoThumb(File video, String folder) async {
    try {
      final frames = await VideoEdit.thumbnails(
        video.path,
        count: 1,
        height: 480,
      );
      final bytes = frames.firstOrNull;
      if (bytes == null) return null;
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/thumb_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await f.writeAsBytes(bytes, flush: true);
      final up = await _media.upload(
        f,
        folder: folder,
        maxBytes: MediaLimits.chatMediaBytes,
      );
      return up.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> sendContact(
    String chatId,
    String senderId, {
    required String name,
    required String phone,
    String? userId,
  }) => _messages(chatId).add({
    ..._base(senderId, MessageType.contact),
    'contact': {'name': name, 'phone': phone, 'userId': ?userId},
  });

  Future<void> sendLocation(
    String chatId,
    String senderId, {
    required String name,
    required double lat,
    required double lng,
    String? address,
  }) => _messages(chatId).add({
    ..._base(senderId, MessageType.location),
    'location': {
      'name': name,
      'lat': lat,
      'lng': lng,
      if (address != null && address.trim().isNotEmpty) 'address': address.trim(),
    },
  });

  /// A sticker from my collection. Not sent in hidden or anonymous mode (the
  /// composer hides the button there), so it only goes to the normal list.
  Future<void> sendSticker(String chatId, String senderId, Map<String, dynamic> sticker) =>
      _messages(chatId).add({
        ..._base(senderId, MessageType.sticker),
        'sticker': sticker,
      });

  /// A live-location card. Where I am now goes to chats/{chatId}/live/{id}
  /// (LiveLocationSharer); this message only says it is live and until when.
  Future<String> sendLiveLocation(
    String chatId,
    String senderId, {
    required double lat,
    required double lng,
    required DateTime until,
    TripDestination? destination,
  }) async {
    final ref = _messages(chatId).doc();
    await ref.set({
      ..._base(senderId, MessageType.location),
      'location': {
        'name': destination == null ? 'Live location' : 'On the way to ${destination.name}',
        'lat': lat,
        'lng': lng,
        'live': {
          'until': Timestamp.fromDate(until),
          if (destination != null) 'dest': destination.toMap(),
        },
      },
    });
    return ref.id;
  }

  /// Business payment request, rendered as an order card in the chat.
  Future<void> sendPaymentRequest(
    String chatId,
    String senderId, {
    required String amount,
    String? note,
  }) => _messages(chatId).add({
    ..._base(senderId, MessageType.order),
    'order': {
      'items': [
        {'name': 'Payment request', 'qty': 1, 'price': amount},
      ],
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    },
  });

  Map<String, dynamic> _pollMap({
    required String question,
    required List<String> options,
    required bool multiple,
    bool anonymous = false,
    bool ranked = false,
    DateTime? closesAt,
  }) => {
    'question': _clean(question),
    'multiple': multiple && !ranked,
    // Only written when on, so a plain poll looks like it always did.
    if (anonymous) 'anonymous': true,
    if (ranked) 'ranked': true,
    if (closesAt != null) 'closesAt': Timestamp.fromDate(closesAt),
    'options': [
      for (var i = 0; i < options.length; i++)
        {'id': 'o$i', 'text': _clean(options[i])},
    ],
  };

  Future<void> sendPoll(
    String chatId,
    String senderId, {
    required String question,
    required List<String> options,
    required bool multiple,
    bool anonymous = false,
    bool ranked = false,
    DateTime? closesAt,
  }) => _messages(chatId).add({
    ..._base(senderId, MessageType.poll),
    'text': _clean(question),
    'poll': _pollMap(
      question: question,
      options: options,
      multiple: multiple,
      anonymous: anonymous,
      ranked: ranked,
      closesAt: closesAt,
    ),
  });

  /// Post a poll later: it waits in chats/{chatId}/scheduled until the
  /// publishScheduledPolls function posts it at [sendAt] (only I can see it).
  Future<void> schedulePoll(
    String chatId,
    String senderId, {
    required String question,
    required List<String> options,
    required bool multiple,
    required DateTime sendAt,
    bool anonymous = false,
    bool ranked = false,
    DateTime? closesAt,
  }) => _db.collection('chats').doc(chatId).collection('scheduled').add({
    'senderId': senderId,
    'type': 'poll',
    'sendAt': Timestamp.fromDate(sendAt),
    'createdAt': FieldValue.serverTimestamp(),
    'poll': _pollMap(
      question: question,
      options: options,
      multiple: multiple,
      anonymous: anonymous,
      ranked: ranked,
      closesAt: closesAt,
    ),
  });

  /// My scheduled polls in [chatId], soonest first.
  Stream<List<ScheduledPoll>> watchScheduledPolls(String chatId, String uid) => _db
      .collection('chats')
      .doc(chatId)
      .collection('scheduled')
      .where('senderId', isEqualTo: uid)
      .snapshots()
      .map((q) {
        final list = [
          for (final d in q.docs)
            if (Poll.fromMap(d.data()['poll']) case final poll? when readTime(d.data()['sendAt']) != null)
              ScheduledPoll(id: d.id, poll: poll, sendAt: readTime(d.data()['sendAt'])!),
        ]..sort((a, b) => a.sendAt.compareTo(b.sendAt));
        return list;
      });

  Future<void> cancelScheduledPoll(String chatId, String id) =>
      _db.collection('chats').doc(chatId).collection('scheduled').doc(id).delete();

  /// Nudge the members who have not voted yet (poll creator only; the server
  /// allows one reminder every 30 minutes). Returns how many were reminded.
  Future<int> remindPollVoters(String chatId, String messageId) => _api.remindPollVoters(chatId, messageId);

  /// Set the disappearing-messages timer ([seconds] 0 = off).
  Future<void> setDisappearingTimer(String chatId, int seconds) => _api.setDisappearingTimer(chatId, seconds);

  /// A GIF from the picker (Tenor). Not sent in hidden or anonymous mode.
  Future<void> sendGif(String chatId, String senderId, Map<String, dynamic> gif) => _messages(chatId).add({
    ..._base(senderId, MessageType.gif),
    'gif': gif,
  });

  /// A shared reminder card. The functions add it to the reminders of
  /// everyone in the chat ([everyone]) or only the sender, and ChitChat
  /// Calendar messages them 60, 30, 15, 10, 5 and 2 minutes before and when
  /// the time comes.
  Future<void> sendReminder(
    String chatId,
    String senderId, {
    required String title,
    required DateTime at,
    String note = '',
    bool everyone = true,
  }) => _messages(chatId).add({
    ..._base(senderId, MessageType.reminder),
    'text': null,
    'reminder': {
      'title': _clean(title),
      if (note.trim().isNotEmpty) 'note': _clean(note.trim()),
      'at': Timestamp.fromDate(at),
      'everyone': everyone,
    },
  });

  /// A task list: pinned at the top of the chat until [expiresAt]; anyone in
  /// the chat ticks items (toggleTask), the others are told and reminded.
  Future<void> sendTaskList(
    String chatId,
    String senderId, {
    required String title,
    required List<String> items,
    required DateTime expiresAt,
  }) => _messages(chatId).add({
    ..._base(senderId, MessageType.tasks),
    'tasks': {
      'title': _clean(title),
      'items': [
        for (var i = 0; i < items.length; i++) {'id': 't$i', 'text': _clean(items[i])},
      ],
      'expiresAt': Timestamp.fromDate(expiresAt),
    },
  });
  /// Task lists in the chat that have not ended yet (the bar at the top).
  Stream<List<ChatMessage>> watchActiveTasks(String chatId) => _messages(chatId)
      .where('tasks.expiresAt', isGreaterThan: Timestamp.now())
      .orderBy('tasks.expiresAt')
      .limit(10)
      .snapshots()
      .map((q) => [
            for (final d in q.docs)
              if (d.data()['deletedForEveryone'] != true) ChatMessage.fromDoc(chatId, d),
          ]);
  Future<void> sendCatalogItem(
    String chatId,
    String senderId,
    Map<String, dynamic> item,
  ) =>
      _messages(chatId)
          .add({..._base(senderId, MessageType.catalog), 'catalogItem': item});

  Future<void> sendOrder(
    String chatId,
    String senderId,
    Map<String, dynamic> order,
  ) =>
      _messages(chatId)
          .add({..._base(senderId, MessageType.order), 'order': order});

  Future<void> sendStatusReply(
    String chatId,
    String senderId,
    String text,
    Map<String, dynamic> status,
  ) => _messages(chatId).add({
    ..._base(senderId, MessageType.text),
    'text': _clean(text),
    'statusReply': status,
  });

  /// Forward to other chats. Media is copied into each target chat's folder
  /// (storage rules only allow a message to point inside its own chat).
  Future<int> forward(
    ChatMessage message,
    String senderId,
    List<String> targetChatIds,
  ) async {
    // A view-once message is never passed on.
    if (message.viewOnce) return 0;
    var count = 0;
    for (final target in targetChatIds) {
      final data = <String, dynamic>{
        ..._base(senderId, message.type),
        'forwarded': true,
        'text': message.text,
      };
      if (message.media != null) {
        final copied = await _copyMedia(message.media!, target);
        data['media'] = message.media!
            .copyWith(path: copied, thumbPath: null)
            .toMap();
      }
      if (message.contact != null) data['contact'] = message.contact;
      if (message.poll != null) {
        // A forwarded poll starts fresh: same question and rules, no closing time.
        data['poll'] = {
          'question': message.poll!.question,
          'multiple': message.poll!.multiple,
          if (message.poll!.anonymous) 'anonymous': true,
          if (message.poll!.ranked) 'ranked': true,
          'options': [
            for (final o in message.poll!.options) {'id': o.id, 'text': o.text},
          ],
        };
      }
      if (message.gif != null) data['gif'] = message.gif;
      if (message.catalogItem != null) {
        data['catalogItem'] = message.catalogItem;
      }
      await _messages(target).add(data);
      count++;
    }
    return count;
  }

  Future<String> _copyMedia(MediaInfo media, String targetChatId) async {
    final dir = await getTemporaryDirectory();
    final name = media.path.split('/').last;
    final file = File('${dir.path}/fwd_$name');
    await _storage.ref(media.path).writeToFile(file);
    final folder = media.path.contains('/voice/')
        ? 'chats/$targetChatId/voice'
        : 'chats/$targetChatId/media';
    final uploaded = await _media.upload(
      file,
      folder: folder,
      maxBytes: MediaLimits.chatMediaBytes,
      fileName: media.fileName,
    );
    return uploaded.path;
  }

  // ── Message actions ──
  Future<void> edit(String chatId, String messageId, String text) =>
      _msg(chatId, messageId).update({
        'text': _clean(text.trim()),
        'edited': true,
        'editedAt': FieldValue.serverTimestamp(),
      });

  Future<void> deleteForEveryone(ChatMessage m) async {
    if (m.isHidden) _hiddenIds.add(m.id);
    await _msg(m.chatId, m.id).update({
      'deletedForEveryone': true,
      'deletedAt': FieldValue.serverTimestamp(),
      'text': null,
      'media': null,
      'poll': null,
      'contact': null,
      'catalogItem': null,
      'replyTo': null,
      if (m.type == MessageType.sticker) 'sticker': null,
      if (m.type == MessageType.gif) 'gif': null,
      // A reminder card: the functions also cancel everyone's reminders.
      if (m.type == MessageType.reminder) 'reminder': null,
    });
    if (m.media != null) await _media.delete(m.media!.path);
  }

  Future<void> deleteForMe(String chatId, String messageId, String uid) =>
      _msg(chatId, messageId).update({
        'deletedFor': FieldValue.arrayUnion([uid]),
      });

  /// Set, change or (emoji == null) remove my reaction.
  /// One message, live (the poll results sheet follows its tally).
  Stream<ChatMessage?> watchMessage(String chatId, String messageId) =>
      _messages(chatId).doc(messageId).snapshots().map((d) => d.exists ? ChatMessage.fromDoc(chatId, d) : null);

  /// The most recently pinned message (the bar under the chat header).
  Stream<ChatMessage?> watchPinned(String chatId) => _db
      .collection('chats')
      .doc(chatId)
      .collection('messages')
      .where('pinnedAt', isNull: false)
      .orderBy('pinnedAt', descending: true)
      .limit(1)
      .snapshots()
      .map((q) => q.docs.isEmpty ? null : ChatMessage.fromDoc(chatId, q.docs.first));

  /// Pin or unpin a message for everyone in the chat.
  Future<void> setMessagePinned(String chatId, String messageId, String uid, bool pinned) => _db
      .collection('chats')
      .doc(chatId)
      .collection('messages')
      .doc(messageId)
      .update(pinned
          ? {'pinnedAt': FieldValue.serverTimestamp(), 'pinnedBy': uid}
          : {'pinnedAt': FieldValue.delete(), 'pinnedBy': FieldValue.delete()});

  Future<void> react(
    String chatId,
    String messageId,
    String uid,
    String? emoji,
  ) =>
      _msg(chatId, messageId)
          .update({'reactions.$uid': emoji ?? FieldValue.delete()});

  Future<void> vote(
    String chatId,
    String messageId,
    String uid,
    List<String> optionIds,
  ) => _messages(chatId)
      .doc(messageId)
      .collection('votes')
      .doc(uid)
      .set({'optionIds': optionIds, 'votedAt': FieldValue.serverTimestamp()});

  /// Votes of a poll: voter uid -> option ids (ranked polls: best first).
  /// [onlyUid] reads just that person's vote, which is all the rules allow in
  /// an anonymous poll; the counts of those come from the message's pollTally.
  Stream<Map<String, List<String>>> watchVotes(
    String chatId,
    String messageId, {
    String? onlyUid,
  }) {
    final votes = _messages(chatId).doc(messageId).collection('votes');
    List<String> ids(Map<String, dynamic>? d) => List<String>.from(d?['optionIds'] ?? const []);
    if (onlyUid != null) {
      return votes.doc(onlyUid).snapshots().map(
        (d) => d.exists ? {onlyUid: ids(d.data())} : <String, List<String>>{},
      );
    }
    return votes.snapshots().map((q) => {for (final d in q.docs) d.id: ids(d.data())});
  }

  /// Receipts for messages I can see (written by my device, so delivered
  /// means this phone has them). `read` also marks delivered. Messages up
  /// to [privateReadAt] were read with read receipts off and never get one.
  Future<void> markReceipts(
    String chatId,
    String uid,
    Iterable<ChatMessage> messages, {
    required bool read,
    DateTime? privateReadAt,
  }) async {
    final updates = <String, Map<String, Object>>{};
    for (final m in messages) {
      if (m.senderId == uid || m.isSystem || m.pending || m.deletedForEveryone) continue;
      final privately = privateReadAt != null && m.createdAt != null && !m.createdAt!.isAfter(privateReadAt);
      final needsDelivered = !m.deliveredTo.containsKey(uid);
      final needsRead = read && !privately && !m.readBy.containsKey(uid);
      if (!needsDelivered && !needsRead) continue;
      updates[m.id] = {
        if (needsDelivered) 'deliveredTo.$uid': FieldValue.serverTimestamp(),
        if (needsRead) 'readBy.$uid': FieldValue.serverTimestamp(),
      };
      if (updates.length >= 450) break;
    }
    if (updates.isEmpty) return;
    final batch = _db.batch();
    updates.forEach((id, u) => batch.update(_msg(chatId, id), u));
    try {
      await batch.commit();
    } catch (_) {
      // One receipt already on the server (another device of mine, a stale
      // cache) fails the whole batch in the rules: send them one by one.
      await Future.wait([
        for (final e in updates.entries) _msg(chatId, e.key).update(e.value).catchError((_) {}),
      ]);
    }
  }

  /// I looked at the chat: delivered and read receipts as my settings allow
  /// (groups always share reads, WhatsApp), and the unread count cleared.
  /// With read receipts off, the time is kept on my inbox row so turning
  /// them on later never reveals what I read meanwhile.
  Future<void> markSeen(
    String chatId,
    String uid,
    Iterable<ChatMessage> messages, {
    required bool group,
    required bool shareReads,
    DateTime? privateReadAt,
    int unread = 0,
  }) async {
    final read = group || shareReads;
    await markReceipts(chatId, uid, messages, read: read, privateReadAt: read && !group ? privateReadAt : null);
    final unseenFromOthers = messages.any((m) =>
        m.senderId != uid && !m.isSystem && m.createdAt != null && (privateReadAt == null || m.createdAt!.isAfter(privateReadAt)));
    final row = <String, Object>{
      if (unread > 0) 'unreadCount': 0,
      if (unread > 0) 'mentioned': false,
      if (!read && unseenFromOthers) 'privateReadAt': FieldValue.serverTimestamp(),
    };
    if (row.isNotEmpty) await _inbox(uid, chatId).update(row);
  }

  /// I played someone's voice message (blue microphone for them).
  Future<void> markPlayed(String chatId, String messageId, String uid) =>
      _messages(chatId).doc(messageId).update({'playedBy.$uid': FieldValue.serverTimestamp()});

  /// "Delivered" (second tick) for messages from others in [chatId] sent
  /// since [since], without opening the chat (DeliveryReceipts). Read
  /// receipts still come only from the chat screen.
  Future<void> markDeliveredSince(String chatId, String uid, DateTime since) async {
    final q = await _messages(chatId)
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
        .orderBy('createdAt')
        .limit(100)
        .get();
    final messages = q.docs.map((d) => ChatMessage.fromDoc(chatId, d));
    await markReceipts(chatId, uid, messages, read: false);
  }

  // ── Per-user chat state (inbox row) ──
  Future<void> markChatRead(String uid, String chatId) =>
      _inbox(uid, chatId).update({'unreadCount': 0, 'mentioned': false});
  Future<void> setPinned(String uid, String chatId, bool pinned) =>
      _inbox(uid, chatId).update({'pinned': pinned});
  Future<void> setArchived(String uid, String chatId, bool archived) =>
      _inbox(uid, chatId).update({'archived': archived});
  Future<void> setMuted(String uid, String chatId, Duration? duration) =>
      _inbox(uid, chatId).update({
        'mutedUntil': duration == null
            ? null
            : Timestamp.fromDate(DateTime.now().add(duration)),
      });
  Future<void> setLabels(String uid, String chatId, List<String> labelIds) =>
      _inbox(uid, chatId).update({'labelIds': labelIds});

  /// Clear history for me only; the others keep their copy.
  Future<void> clearChat(String uid, String chatId) => _inbox(
    uid,
    chatId,
  ).update({'clearedAt': FieldValue.serverTimestamp(), 'unreadCount': 0});

  /// Delete a direct chat for me: hide it and clear my history.
  Future<void> deleteChat(String uid, String chatId) =>
      _inbox(uid, chatId).update({
        'hidden': true,
        'clearedAt': FieldValue.serverTimestamp(),
        'unreadCount': 0,
      });

  // ── Server actions ──
  Future<String> openDirectChat(String otherUid) =>
      _api.createDirectChat(otherUid);
  Future<void> leaveGroup(String chatId) => _api.leaveGroup(chatId);

  Future<String> uploadGroupPhoto(String chatId, File file) async {
    final compressed = await _media.compressImage(file, maxEdge: 800);
    final r = await _media.upload(
      compressed,
      folder: 'groups/$chatId',
      maxBytes: MediaLimits.avatarBytes,
    );
    return r.path;
  }

  Never fail(Object e) => throw AppException.from(e);
}

final chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepository(
    ref.watch(firestoreProvider),
    ref.watch(storageProvider),
    ref.watch(mediaServiceProvider),
    ref.watch(functionsApiProvider),
    ref.watch(brandProvider).features.contentFilter,
    local: ref.watch(localDbProvider),
    owner: ref.watch(currentUidProvider),
    archive: ref.watch(chatArchiveProvider),
  ),
);
