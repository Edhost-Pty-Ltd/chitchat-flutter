import 'package:freezed_annotation/freezed_annotation.dart';

part 'cart.freezed.dart';
part 'cart.g.dart';

/// Shopping cart item
@freezed
abstract class CartItem with _$CartItem {
  const factory CartItem({
    required String itemId,
    required String name,
    required double price,
    required int quantity,
    String? description,
    String? imagePath,
    String? sellerId,
    String? sellerName,
  }) = _CartItem;

  factory CartItem.fromJson(Map<String, dynamic> json) =>
      _$CartItemFromJson(json);
}

/// Order status tracking
enum OrderStatus {
  pending,
  confirmed,
  processing,
  shipped,
  outForDelivery,
  delivered,
  cancelled,
}

extension OrderStatusX on OrderStatus {
  String get label => switch (this) {
    OrderStatus.pending => 'Pending',
    OrderStatus.confirmed => 'Confirmed',
    OrderStatus.processing => 'Processing',
    OrderStatus.shipped => 'Shipped',
    OrderStatus.outForDelivery => 'Out for delivery',
    OrderStatus.delivered => 'Delivered',
    OrderStatus.cancelled => 'Cancelled',
  };

  String get description => switch (this) {
    OrderStatus.pending => 'Waiting for confirmation',
    OrderStatus.confirmed => 'Order confirmed by seller',
    OrderStatus.processing => 'Preparing your order',
    OrderStatus.shipped => 'Order has been shipped',
    OrderStatus.outForDelivery => 'On the way to you',
    OrderStatus.delivered => 'Order completed',
    OrderStatus.cancelled => 'Order was cancelled',
  };

  double get progress => switch (this) {
    OrderStatus.pending => 0.0,
    OrderStatus.confirmed => 0.2,
    OrderStatus.processing => 0.4,
    OrderStatus.shipped => 0.6,
    OrderStatus.outForDelivery => 0.8,
    OrderStatus.delivered => 1.0,
    OrderStatus.cancelled => 0.0,
  };
}

/// Order model
@freezed
abstract class Order with _$Order {
  const factory Order({
    required String orderId,
    required String customerId,
    required String sellerId,
    required String sellerName,
    required List<CartItem> items,
    required double subtotal,
    required double tax,
    required double deliveryFee,
    required double total,
    required OrderStatus status,
    required DateTime createdAt,
    DateTime? updatedAt,
    String? deliveryAddress,
    String? deliveryNotes,
    String? trackingNumber,
    String? chatId,
  }) = _Order;

  factory Order.fromJson(Map<String, dynamic> json) => _$OrderFromJson(json);

  const Order._();

  double get itemsCount => items.fold(0, (sum, item) => sum + item.quantity);
}

/// Payment method
enum PaymentMethod { card, applePay, googlePay, cash }

extension PaymentMethodX on PaymentMethod {
  String get label => switch (this) {
    PaymentMethod.card => 'Credit/Debit Card',
    PaymentMethod.applePay => 'Apple Pay',
    PaymentMethod.googlePay => 'Google Pay',
    PaymentMethod.cash => 'Cash on Delivery',
  };
}
