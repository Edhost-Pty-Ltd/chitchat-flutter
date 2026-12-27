import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:material_ui/material_ui.dart';
import 'package:ionicons/ionicons.dart';

import 'cart.dart' show OrderStatus;

export 'cart.dart' show OrderStatus, OrderStatusX;

/// The number in a catalog price ("R50", "From R120", "R1 299.99"), or null.
double? parsePrice(String text) {
  final m = RegExp(r'\d+(?:[ ,]\d{3})*(?:\.\d{1,2})?').firstMatch(text);
  if (m == null) return null;
  return double.tryParse(m.group(0)!.replaceAll(RegExp('[ ,]'), ''));
}

/// One line of an order: a catalog item and how many.
class ShopOrderItem {
  const ShopOrderItem({
    required this.itemId,
    required this.name,
    required this.priceText,
    required this.unitPrice,
    required this.qty,
    this.imagePath,
  });

  final String itemId;
  final String name;

  /// The price as the business wrote it.
  final String priceText;

  /// [priceText] as a number (0 when it has none).
  final double unitPrice;
  final int qty;
  final String? imagePath;

  double get lineTotal => unitPrice * qty;

  Map<String, dynamic> toMap() => {
        'itemId': itemId,
        'name': name,
        'priceText': priceText,
        'unitPrice': unitPrice,
        'qty': qty,
        'imagePath': ?imagePath,
      };

  factory ShopOrderItem.fromMap(Map m) => ShopOrderItem(
        itemId: m['itemId'] as String? ?? '',
        name: m['name'] as String? ?? '',
        priceText: m['priceText'] as String? ?? '',
        unitPrice: (m['unitPrice'] as num?)?.toDouble() ?? 0,
        qty: (m['qty'] as num?)?.toInt() ?? 1,
        imagePath: m['imagePath'] as String?,
      );
}

/// How the order was paid. [demo]: no money moved (test payments).
class ShopPayment {
  const ShopPayment({required this.method, required this.reference, this.last4, this.demo = true});
  final String method; // card | applePay | googlePay
  final String reference;
  final String? last4;
  final bool demo;

  String get label => switch (method) {
        'applePay' => 'Apple Pay',
        'googlePay' => 'Google Pay',
        _ => last4 == null ? 'Card' : 'Card •••• $last4',
      };

  IconData get icon => switch (method) {
        'applePay' => Ionicons.logoApple,
        'googlePay' => Ionicons.logoGoogle,
        _ => Ionicons.cardOutline,
      };

  Map<String, dynamic> toMap() => {'method': method, 'reference': reference, 'last4': ?last4, 'demo': demo};

  factory ShopPayment.fromMap(Map m) => ShopPayment(
        method: m['method'] as String? ?? 'card',
        reference: m['reference'] as String? ?? '',
        last4: m['last4'] as String?,
        demo: m['demo'] != false,
      );
}

/// chats/{chatId}/orders/{id}: an order a customer placed with a business
/// from its catalog in their chat. The customer creates it (paid); the
/// business moves it along (firestore.rules).
class ShopOrder {
  const ShopOrder({
    required this.id,
    required this.chatId,
    required this.customerId,
    required this.customerName,
    required this.sellerId,
    required this.sellerName,
    required this.items,
    required this.subtotal,
    required this.deliveryFee,
    required this.total,
    required this.status,
    required this.payment,
    this.deliveryAddress,
    this.deliveryLat,
    this.deliveryLng,
    this.deliveryNotes,
    this.createdAt,
    this.updatedAt,
    this.statusAt = const {},
  });

  final String id;
  final String chatId;
  final String customerId;
  final String customerName;
  final String sellerId;
  final String sellerName;
  final List<ShopOrderItem> items;
  final double subtotal;
  final double deliveryFee;
  final double total;
  final OrderStatus status;
  final ShopPayment? payment;
  final String? deliveryAddress;

  /// The confirmed map point of [deliveryAddress], when there is one.
  final double? deliveryLat;
  final double? deliveryLng;
  final String? deliveryNotes;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// When it reached each status (status name -> time).
  final Map<String, DateTime> statusAt;

  /// South African prices include 15% VAT: the VAT part of [total].
  double get vatIncluded => total * 15 / 115;

  int get itemCount => items.fold(0, (s, i) => s + i.qty);

  /// "#3F9A2C1B": what people read out and see on the receipt.
  String get number => '#${id.replaceAll('-', '').substring(0, 8).toUpperCase()}';

  bool get isActive => status != OrderStatus.delivered && status != OrderStatus.cancelled;

  /// Snapshot on the chat message (the card reads the live order too).
  Map<String, dynamic> toMessage() => {
        'orderId': id,
        'number': number,
        'items': [for (final i in items) i.toMap()],
        'total': total,
        'itemCount': itemCount,
        'sellerId': sellerId,
        'paid': payment != null,
      };

  factory ShopOrder.fromMap(String id, String chatId, Map<String, dynamic> m) {
    DateTime? time(Object? v) => switch (v) {
          Timestamp t => t.toDate(),
          int ms => DateTime.fromMillisecondsSinceEpoch(ms),
          _ => null,
        };
    final at = <String, DateTime>{};
    final raw = m['statusAt'];
    if (raw is Map) {
      for (final e in raw.entries) {
        final t = time(e.value);
        if (t != null) at['${e.key}'] = t;
      }
    }
    return ShopOrder(
      id: id,
      chatId: chatId,
      customerId: m['customerId'] as String? ?? '',
      customerName: m['customerName'] as String? ?? '',
      sellerId: m['sellerId'] as String? ?? '',
      sellerName: m['sellerName'] as String? ?? '',
      items: [
        for (final e in (m['items'] as List? ?? const []))
          if (e is Map) ShopOrderItem.fromMap(e),
      ],
      subtotal: (m['subtotal'] as num?)?.toDouble() ?? 0,
      deliveryFee: (m['deliveryFee'] as num?)?.toDouble() ?? 0,
      total: (m['total'] as num?)?.toDouble() ?? 0,
      status: OrderStatus.values.firstWhere((s) => s.name == m['status'], orElse: () => OrderStatus.pending),
      payment: m['payment'] is Map ? ShopPayment.fromMap(m['payment'] as Map) : null,
      deliveryAddress: m['deliveryAddress'] as String?,
      deliveryLat: (_loc(m)?['lat'] as num?)?.toDouble(),
      deliveryLng: (_loc(m)?['lng'] as num?)?.toDouble(),
      deliveryNotes: m['deliveryNotes'] as String?,
      createdAt: time(m['createdAt']),
      updatedAt: time(m['updatedAt']),
      statusAt: at,
    );
  }
}

Map? _loc(Map<String, dynamic> m) => m['deliveryLocation'] is Map ? m['deliveryLocation'] as Map : null;

/// The steps an order goes through (cancelled is separate).
const orderSteps = [
  OrderStatus.pending,
  OrderStatus.confirmed,
  OrderStatus.processing,
  OrderStatus.shipped,
  OrderStatus.outForDelivery,
  OrderStatus.delivered,
];

/// Status colour and icon.
(Color, IconData) orderStatusVisuals(OrderStatus s) => switch (s) {
      OrderStatus.pending => (const Color(0xFFF59E0B), Ionicons.timeOutline),
      OrderStatus.confirmed => (const Color(0xFF10B981), Ionicons.checkmarkCircleOutline),
      OrderStatus.processing => (const Color(0xFF8B5CF6), Ionicons.cubeOutline),
      OrderStatus.shipped => (const Color(0xFF3B82F6), Ionicons.paperPlaneOutline),
      OrderStatus.outForDelivery => (const Color(0xFF0EA5E9), Ionicons.bicycleOutline),
      OrderStatus.delivered => (const Color(0xFF16A34A), Ionicons.bagCheckOutline),
      OrderStatus.cancelled => (const Color(0xFFE84343), Ionicons.closeCircleOutline),
    };

/// What the customer reads for each status.
String orderStatusLine(OrderStatus s, {required bool seller}) => switch (s) {
      OrderStatus.pending => seller ? 'New order: confirm it' : 'Waiting for the business to confirm',
      OrderStatus.confirmed => seller ? 'Confirmed' : 'Confirmed by the business',
      OrderStatus.processing => seller ? 'Being prepared' : 'Your order is being prepared',
      OrderStatus.shipped => seller ? 'Shipped' : 'Your order is on its way',
      OrderStatus.outForDelivery => seller ? 'Out for delivery' : 'Out for delivery: arriving soon',
      OrderStatus.delivered => seller ? 'Delivered' : 'Delivered. Enjoy!',
      OrderStatus.cancelled => 'Cancelled',
    };
