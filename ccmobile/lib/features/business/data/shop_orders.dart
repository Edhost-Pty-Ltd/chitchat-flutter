import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../chats/data/chat_repository.dart';
import '../domain/shop_order.dart';

/// Orders placed from a business catalog inside a chat:
/// chats/{chatId}/orders/{orderId} (firestore.rules). The customer creates
/// the order already paid; only the business changes its status after that
/// (the customer may cancel while it is still pending).
class ShopOrders {
  ShopOrders(this._db, this._chats);
  final FirebaseFirestore _db;
  final ChatRepository _chats;

  CollectionReference<Map<String, dynamic>> _col(String chatId) =>
      _db.collection('chats').doc(chatId).collection('orders');

  /// Demo payment reference ("CC-7Q4K9X2M").
  static String newReference() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return 'CC-${List.generate(8, (_) => chars[r.nextInt(chars.length)]).join()}';
  }

  /// Save the paid order and post its card in the chat.
  Future<ShopOrder> place({
    required String chatId,
    required String customerId,
    required String customerName,
    required String sellerId,
    required String sellerName,
    required List<ShopOrderItem> items,
    required ShopPayment payment,
    String? deliveryAddress,
    double? deliveryLat,
    double? deliveryLng,
    String? deliveryNotes,
  }) async {
    final ref = _col(chatId).doc();
    final subtotal = items.fold<double>(0, (s, i) => s + i.lineTotal);
    const deliveryFee = 0.0;
    final order = ShopOrder(
      id: ref.id,
      chatId: chatId,
      customerId: customerId,
      customerName: customerName,
      sellerId: sellerId,
      sellerName: sellerName,
      items: items,
      subtotal: subtotal,
      deliveryFee: deliveryFee,
      total: subtotal + deliveryFee,
      status: OrderStatus.pending,
      payment: payment,
      deliveryAddress: deliveryAddress,
      deliveryLat: deliveryLat,
      deliveryLng: deliveryLng,
      deliveryNotes: deliveryNotes,
      createdAt: DateTime.now(),
      statusAt: {OrderStatus.pending.name: DateTime.now()},
    );
    try {
      await ref.set({
        'customerId': customerId,
        'customerName': customerName,
        'sellerId': sellerId,
        'sellerName': sellerName,
        'items': [for (final i in items) i.toMap()],
        'subtotal': subtotal,
        'deliveryFee': deliveryFee,
        'total': order.total,
        'currency': 'ZAR',
        'status': OrderStatus.pending.name,
        'payment': payment.toMap(),
        'deliveryAddress': ?deliveryAddress,
        if (deliveryLat != null && deliveryLng != null) 'deliveryLocation': {'lat': deliveryLat, 'lng': deliveryLng},
        'deliveryNotes': ?deliveryNotes,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'statusAt': {OrderStatus.pending.name: FieldValue.serverTimestamp()},
      });
      await _chats.sendOrder(chatId, customerId, order.toMessage());
    } catch (e) {
      throw AppException.from(e);
    }
    return order;
  }

  /// The business moves the order along (or the customer cancels it).
  Future<void> setStatus(ShopOrder order, OrderStatus status) async {
    try {
      await _col(order.chatId).doc(order.id).update({
        'status': status.name,
        'updatedAt': FieldValue.serverTimestamp(),
        'statusAt.${status.name}': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      throw AppException.from(e);
    }
  }

  Stream<ShopOrder?> watch(String chatId, String orderId) => _col(chatId)
      .doc(orderId)
      .snapshots()
      .map((d) => d.exists ? ShopOrder.fromMap(d.id, chatId, d.data()!) : null);

  /// The newest orders of a chat (the status bar shows the latest open one).
  Stream<List<ShopOrder>> watchRecent(String chatId) => _col(chatId)
      .orderBy('createdAt', descending: true)
      .limit(10)
      .snapshots()
      .map((q) => [for (final d in q.docs) ShopOrder.fromMap(d.id, chatId, d.data())]);
}

final shopOrdersProvider = Provider<ShopOrders>(
  (ref) => ShopOrders(ref.watch(firestoreProvider), ref.watch(chatRepositoryProvider)),
);

/// One order, live.
final shopOrderProvider = StreamProvider.autoDispose
    .family<ShopOrder?, ({String chatId, String orderId})>(
  (ref, k) => ref.watch(shopOrdersProvider).watch(k.chatId, k.orderId),
);

/// The newest order of the chat that is still open, live (null when none).
final activeShopOrderProvider = StreamProvider.autoDispose.family<ShopOrder?, String>((ref, chatId) {
  if (ref.watch(currentUidProvider) == null) return Stream.value(null);
  return ref.watch(shopOrdersProvider).watchRecent(chatId).map(
        // Open orders, and one delivered in the last day (so the customer
        // sees that it arrived).
        (list) => list.where((o) {
          if (o.isActive) return true;
          final at = o.updatedAt;
          return o.status == OrderStatus.delivered && at != null && DateTime.now().difference(at) < const Duration(hours: 24);
        }).firstOrNull,
      );
});
