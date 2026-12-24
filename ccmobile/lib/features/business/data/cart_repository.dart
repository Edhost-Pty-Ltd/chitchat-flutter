import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/cart.dart';

/// Shopping cart state management
class CartNotifier extends Notifier<List<CartItem>> {
  @override
  List<CartItem> build() => [];

  void addItem(CartItem item) {
    final existing = state.where((i) => i.itemId == item.itemId).firstOrNull;
    if (existing != null) {
      state = [
        for (final i in state)
          if (i.itemId == item.itemId)
            i.copyWith(quantity: i.quantity + item.quantity)
          else
            i,
      ];
    } else {
      state = [...state, item];
    }
  }

  void removeItem(String itemId) {
    state = state.where((i) => i.itemId != itemId).toList();
  }

  void updateQuantity(String itemId, int quantity) {
    if (quantity <= 0) {
      removeItem(itemId);
      return;
    }
    state = [
      for (final i in state)
        if (i.itemId == itemId) i.copyWith(quantity: quantity) else i,
    ];
  }

  void clear() {
    state = [];
  }

  double get subtotal => state.fold(0, (sum, item) => sum + (item.price * item.quantity));

  double get tax => subtotal * 0.15; // 15% VAT

  double get deliveryFee => subtotal > 500 ? 0 : 50; // Free delivery over R500

  double get total => subtotal + tax + deliveryFee;

  int get itemCount => state.fold(0, (sum, item) => sum + item.quantity);
}

final cartProvider = NotifierProvider<CartNotifier, List<CartItem>>(CartNotifier.new);

/// Order history
final ordersProvider = FutureProvider.family<List<Order>, String>((ref, userId) async {
  // TODO: Fetch from Firestore orders/{orderId}
  // For now, return mock data
  return [];
});

/// Active orders (pending, confirmed, processing, shipped, out for delivery)
final activeOrdersProvider = Provider.family<List<Order>, String>((ref, userId) {
  final orders = ref.watch(ordersProvider(userId)).value ?? [];
  return orders.where((o) => o.status != OrderStatus.delivered && o.status != OrderStatus.cancelled).toList();
});
