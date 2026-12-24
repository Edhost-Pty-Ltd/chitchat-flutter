// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'cart.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_CartItem _$CartItemFromJson(Map<String, dynamic> json) => _CartItem(
  itemId: json['itemId'] as String,
  name: json['name'] as String,
  price: (json['price'] as num).toDouble(),
  quantity: (json['quantity'] as num).toInt(),
  description: json['description'] as String?,
  imagePath: json['imagePath'] as String?,
  sellerId: json['sellerId'] as String?,
  sellerName: json['sellerName'] as String?,
);

Map<String, dynamic> _$CartItemToJson(_CartItem instance) => <String, dynamic>{
  'itemId': instance.itemId,
  'name': instance.name,
  'price': instance.price,
  'quantity': instance.quantity,
  'description': instance.description,
  'imagePath': instance.imagePath,
  'sellerId': instance.sellerId,
  'sellerName': instance.sellerName,
};

_Order _$OrderFromJson(Map<String, dynamic> json) => _Order(
  orderId: json['orderId'] as String,
  customerId: json['customerId'] as String,
  sellerId: json['sellerId'] as String,
  sellerName: json['sellerName'] as String,
  items: (json['items'] as List<dynamic>)
      .map((e) => CartItem.fromJson(e as Map<String, dynamic>))
      .toList(),
  subtotal: (json['subtotal'] as num).toDouble(),
  tax: (json['tax'] as num).toDouble(),
  deliveryFee: (json['deliveryFee'] as num).toDouble(),
  total: (json['total'] as num).toDouble(),
  status: $enumDecode(_$OrderStatusEnumMap, json['status']),
  createdAt: DateTime.parse(json['createdAt'] as String),
  updatedAt: json['updatedAt'] == null
      ? null
      : DateTime.parse(json['updatedAt'] as String),
  deliveryAddress: json['deliveryAddress'] as String?,
  deliveryNotes: json['deliveryNotes'] as String?,
  trackingNumber: json['trackingNumber'] as String?,
  chatId: json['chatId'] as String?,
);

Map<String, dynamic> _$OrderToJson(_Order instance) => <String, dynamic>{
  'orderId': instance.orderId,
  'customerId': instance.customerId,
  'sellerId': instance.sellerId,
  'sellerName': instance.sellerName,
  'items': instance.items,
  'subtotal': instance.subtotal,
  'tax': instance.tax,
  'deliveryFee': instance.deliveryFee,
  'total': instance.total,
  'status': _$OrderStatusEnumMap[instance.status]!,
  'createdAt': instance.createdAt.toIso8601String(),
  'updatedAt': instance.updatedAt?.toIso8601String(),
  'deliveryAddress': instance.deliveryAddress,
  'deliveryNotes': instance.deliveryNotes,
  'trackingNumber': instance.trackingNumber,
  'chatId': instance.chatId,
};

const _$OrderStatusEnumMap = {
  OrderStatus.pending: 'pending',
  OrderStatus.confirmed: 'confirmed',
  OrderStatus.processing: 'processing',
  OrderStatus.shipped: 'shipped',
  OrderStatus.outForDelivery: 'outForDelivery',
  OrderStatus.delivered: 'delivered',
  OrderStatus.cancelled: 'cancelled',
};
