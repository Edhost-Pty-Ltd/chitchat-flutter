import 'package:chitchat/features/business/domain/shop_order.dart';
import 'package:chitchat/features/business/widgets/order_receipt.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('catalog prices become numbers', () {
    expect(parsePrice('R50'), 50);
    expect(parsePrice('From R120'), 120);
    expect(parsePrice('R1 299.99'), 1299.99);
    expect(parsePrice('R1,299'), 1299);
    expect(parsePrice('Ask us'), isNull);
  });

  ShopOrder order() => ShopOrder.fromMap('3f9a2c1b-aaaa', 'c1', {
        'customerId': 'alice',
        'customerName': 'Alice',
        'sellerId': 'bob',
        'sellerName': 'Bob Bakes',
        'items': [
          {'itemId': 'i1', 'name': 'Cake', 'priceText': 'R115', 'unitPrice': 115, 'qty': 2},
        ],
        'subtotal': 230,
        'deliveryFee': 0,
        'total': 230,
        'status': 'shipped',
        'payment': {'method': 'card', 'reference': 'CC-TEST', 'last4': '4242', 'demo': true},
        'createdAt': DateTime(2025, 1, 2, 10).millisecondsSinceEpoch,
        'statusAt': {'pending': DateTime(2025, 1, 2, 10).millisecondsSinceEpoch},
      });

  test('order reads back with its status, number, VAT and payment', () {
    final o = order();
    expect(o.status, OrderStatus.shipped);
    expect(o.number, '#3F9A2C1B');
    expect(o.itemCount, 2);
    expect(o.vatIncluded, closeTo(30, 0.001));
    expect(o.payment!.label, 'Card •••• 4242');
    expect(o.isActive, isTrue);
    expect(o.statusAt.keys, ['pending']);
  });

  testWidgets('receipt shows the lines and the total paid', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: OrderReceipt(order: order())))));
    expect(find.text('Bob Bakes'), findsOneWidget);
    expect(find.text('Cake'), findsOneWidget);
    expect(find.text('PAID'), findsOneWidget);
    expect(find.textContaining('230'), findsWidgets);
  });
}
