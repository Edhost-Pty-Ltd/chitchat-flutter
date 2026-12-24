import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../domain/cart.dart';

// Alias to avoid name collision with Firestore's own `Order` type.
typedef AppOrder = Order;

/// Persistence layer for [Order] documents in Firestore.
///
/// Firestore path: `orders/{orderId}`
/// Indexed query: `chatId == x && status not-in [delivered, cancelled]`
class OrderService {
  OrderService(this._db);
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('orders');

  // ── Writes ────────────────────────────────────────────────────────────────

  Future<void> saveOrder(Order order) async {
    await _col.doc(order.orderId).set({
      'orderId': order.orderId,
      'customerId': order.customerId,
      'sellerId': order.sellerId,
      'sellerName': order.sellerName,
      'items': [
        for (final i in order.items)
          {
            'itemId': i.itemId,
            'name': i.name,
            'price': i.price,
            'quantity': i.quantity,
            if (i.description != null) 'description': i.description,
            if (i.imagePath != null) 'imagePath': i.imagePath,
          },
      ],
      'subtotal': order.subtotal,
      'tax': order.tax,
      'deliveryFee': order.deliveryFee,
      'total': order.total,
      'status': order.status.name,
      'createdAt': Timestamp.fromDate(order.createdAt),
      if (order.updatedAt != null)
        'updatedAt': Timestamp.fromDate(order.updatedAt!),
      if (order.deliveryAddress != null)
        'deliveryAddress': order.deliveryAddress,
      if (order.deliveryNotes != null) 'deliveryNotes': order.deliveryNotes,
      if (order.chatId != null) 'chatId': order.chatId,
    });
  }

  Future<void> updateStatus(String orderId, OrderStatus status) async {
    await _col.doc(orderId).update({
      'status': status.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // ── Reads ─────────────────────────────────────────────────────────────────

  /// The most recent non-terminal order for a given chat, as a live stream.
  /// Returns `null` when there is no active order.
  Stream<Order?> watchActiveOrderForChat(String chatId) {
    return _col
        .where('chatId', isEqualTo: chatId)
        .where(
          'status',
          whereNotIn: [OrderStatus.delivered.name, OrderStatus.cancelled.name],
        )
        .orderBy('createdAt', descending: true)
        .limit(1)
        .snapshots()
        .map((snap) {
          if (snap.docs.isEmpty) return null;
          return _fromMap(snap.docs.first.data());
        });
  }

  /// All orders for a user (most recent first).
  Stream<List<Order>> watchOrdersForUser(String uid) {
    return _col
        .where('customerId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs.map((d) => _fromMap(d.data())).toList());
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  static Order _fromMap(Map<String, dynamic> m) {
    return Order(
      orderId: m['orderId'] as String,
      customerId: m['customerId'] as String,
      sellerId: m['sellerId'] as String,
      sellerName: m['sellerName'] as String? ?? '',
      items: ((m['items'] as List?) ?? []).map((e) {
        final i = e as Map<String, dynamic>;
        return CartItem(
          itemId: i['itemId'] as String? ?? '',
          name: i['name'] as String? ?? '',
          price: (i['price'] as num).toDouble(),
          quantity: (i['quantity'] as num).toInt(),
          description: i['description'] as String?,
          imagePath: i['imagePath'] as String?,
        );
      }).toList(),
      subtotal: (m['subtotal'] as num).toDouble(),
      tax: (m['tax'] as num).toDouble(),
      deliveryFee: (m['deliveryFee'] as num).toDouble(),
      total: (m['total'] as num).toDouble(),
      status: OrderStatus.values.firstWhere(
        (s) => s.name == m['status'],
        orElse: () => OrderStatus.pending,
      ),
      createdAt: (m['createdAt'] as Timestamp).toDate(),
      updatedAt: m['updatedAt'] != null
          ? (m['updatedAt'] as Timestamp).toDate()
          : null,
      deliveryAddress: m['deliveryAddress'] as String?,
      deliveryNotes: m['deliveryNotes'] as String?,
      chatId: m['chatId'] as String?,
    );
  }
}

// ── Providers ──────────────────────────────────────────────────────────────

final orderServiceProvider = Provider<OrderService>((ref) {
  return OrderService(ref.watch(firestoreProvider));
});

/// Live active order for a specific chat. Null when none.
final chatActiveOrderProvider = StreamProvider.autoDispose
    .family<Order?, String>((ref, chatId) {
      return ref.watch(orderServiceProvider).watchActiveOrderForChat(chatId);
    });

/// All orders for the current user.
final userOrdersProvider = StreamProvider.autoDispose
    .family<List<Order>, String>((ref, uid) {
      return ref.watch(orderServiceProvider).watchOrdersForUser(uid);
    });
