import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/storage/media_service.dart';

class ChatLabel {
  const ChatLabel({required this.id, required this.title, required this.chatIds});
  final String id;
  final String title;
  final List<String> chatIds;
}

class CatalogItem {
  const CatalogItem({required this.id, required this.name, required this.price, this.description, this.imagePath, this.collectionId, this.available = true});
  final String id;
  final String name;
  /// Free text, as in RN ("R50", "From R120").
  final String price;
  final String? description;
  final String? imagePath;
  final String? collectionId;
  final bool available;

  factory CatalogItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return CatalogItem(
      id: d.id,
      name: m['name'] as String? ?? '',
      price: m['price'] as String? ?? '',
      description: m['description'] as String?,
      imagePath: m['imagePath'] as String?,
      collectionId: m['collectionId'] as String?,
      available: m['available'] != false,
    );
  }

  /// Snapshot sent inside a chat message (type 'catalog').
  Map<String, dynamic> toMessage(String ownerUid) => {
        'id': id,
        'ownerUid': ownerUid,
        'name': name,
        'price': price,
        'description': ?description,
        'imagePath': ?imagePath,
      };
}

class CatalogCollection {
  const CatalogCollection({required this.id, required this.name, this.emoji});
  final String id;
  final String name;
  final String? emoji;
}

class BroadcastList {
  const BroadcastList({required this.id, required this.name, required this.recipients, this.lastSentAt, this.lastMessage});
  final String id;
  final String name;
  final List<String> recipients;
  final DateTime? lastSentAt;
  final String? lastMessage;
}

class BusinessRepository {
  BusinessRepository(this._db, this._media, this._api);
  final FirebaseFirestore _db;
  final MediaService _media;
  final FunctionsApi _api;

  CollectionReference<Map<String, dynamic>> _col(String uid, String name) => _db.collection('users').doc(uid).collection(name);

  // ── Labels ──
  Stream<List<ChatLabel>> watchLabels(String uid) => _col(uid, 'labels').orderBy('title').snapshots().map(
        (q) => q.docs
            .map((d) => ChatLabel(id: d.id, title: d.data()['title'] as String? ?? '', chatIds: List<String>.from(d.data()['chatIds'] ?? const [])))
            .toList(),
      );
  Future<void> saveLabel(String uid, {String? id, required String title, List<String> chatIds = const []}) =>
      (id == null ? _col(uid, 'labels').doc() : _col(uid, 'labels').doc(id)).set({'title': title.trim(), 'chatIds': chatIds});
  Future<void> deleteLabel(String uid, String id) => _col(uid, 'labels').doc(id).delete();
  Future<void> toggleChatInLabel(String uid, ChatLabel label, String chatId, bool add) => _col(uid, 'labels').doc(label.id).update({
        'chatIds': add ? FieldValue.arrayUnion([chatId]) : FieldValue.arrayRemove([chatId]),
      });

  // ── Catalogue ──
  Stream<List<CatalogItem>> watchCatalog(String uid) =>
      _col(uid, 'catalogItems').orderBy('name').snapshots().map((q) => q.docs.map(CatalogItem.fromDoc).toList());
  Stream<List<CatalogCollection>> watchCollections(String uid) => _col(uid, 'catalogCollections').orderBy('name').snapshots().map(
        (q) => q.docs.map((d) => CatalogCollection(id: d.id, name: d.data()['name'] as String? ?? '', emoji: d.data()['emoji'] as String?)).toList(),
      );

  Future<void> saveItem(String uid, {String? id, required String name, required String price, String? description, File? image, String? existingImagePath, String? collectionId, bool available = true}) async {
    String? imagePath = existingImagePath;
    if (image != null) {
      final compressed = await _media.compressImage(image, maxEdge: 1200);
      imagePath = (await _media.upload(compressed, folder: 'catalog/$uid', maxBytes: MediaLimits.avatarBytes)).path;
    }
    final ref = id == null ? _col(uid, 'catalogItems').doc() : _col(uid, 'catalogItems').doc(id);
    await ref.set({
      'name': name.trim(),
      'price': price.trim(),
      'description': description?.trim().isEmpty ?? true ? null : description!.trim(),
      'imagePath': imagePath,
      'collectionId': collectionId,
      'available': available,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteItem(String uid, CatalogItem item) async {
    await _col(uid, 'catalogItems').doc(item.id).delete();
    if (item.imagePath != null) await _media.delete(item.imagePath!);
  }

  Future<void> saveCollection(String uid, {String? id, required String name, String? emoji}) =>
      (id == null ? _col(uid, 'catalogCollections').doc() : _col(uid, 'catalogCollections').doc(id)).set({'name': name.trim(), 'emoji': emoji});
  Future<void> deleteCollection(String uid, String id) => _col(uid, 'catalogCollections').doc(id).delete();

  // ── Broadcast lists ──
  Stream<List<BroadcastList>> watchBroadcasts(String uid) => _col(uid, 'broadcastLists').snapshots().map(
        (q) => q.docs
            .map((d) => BroadcastList(
                  id: d.id,
                  name: d.data()['name'] as String? ?? '',
                  recipients: List<String>.from(d.data()['recipients'] ?? const []),
                  lastSentAt: (d.data()['lastSentAt'] as Timestamp?)?.toDate(),
                  lastMessage: d.data()['lastMessage'] as String?,
                ))
            .toList()
          ..sort((a, b) => (b.lastSentAt ?? DateTime(0)).compareTo(a.lastSentAt ?? DateTime(0))),
      );
  Future<String> saveBroadcast(String uid, {String? id, required String name, required List<String> recipients}) async {
    final ref = id == null ? _col(uid, 'broadcastLists').doc() : _col(uid, 'broadcastLists').doc(id);
    await ref.set({'name': name.trim(), 'recipients': recipients}, SetOptions(merge: true));
    return ref.id;
  }

  Future<void> deleteBroadcast(String uid, String id) => _col(uid, 'broadcastLists').doc(id).delete();
  Future<({int sent, int skipped})> sendBroadcast(String listId, String text) => _api.sendBroadcast(listId, type: 'text', text: text);
}

final businessRepositoryProvider = Provider<BusinessRepository>(
  (ref) => BusinessRepository(ref.watch(firestoreProvider), ref.watch(mediaServiceProvider), ref.watch(functionsApiProvider)),
);

final chatLabelsProvider = StreamProvider<List<ChatLabel>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(businessRepositoryProvider).watchLabels(uid);
});

/// Any business's catalogue (mine, or the one I am chatting with).
final catalogProvider = StreamProvider.family<List<CatalogItem>, String>(
  (ref, uid) => ref.watch(businessRepositoryProvider).watchCatalog(uid),
);
final catalogCollectionsProvider = StreamProvider.family<List<CatalogCollection>, String>(
  (ref, uid) => ref.watch(businessRepositoryProvider).watchCollections(uid),
);

final broadcastListsProvider = StreamProvider<List<BroadcastList>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(businessRepositoryProvider).watchBroadcasts(uid);
});
