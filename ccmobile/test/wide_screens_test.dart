import 'package:chitchat/app/brand_config.dart';
import 'package:chitchat/core/firebase/firebase_providers.dart';
import 'package:chitchat/core/firebase/session_claims.dart';
import 'package:chitchat/features/business/data/business_plan.dart';
import 'package:chitchat/features/business/screens/subscription_screen.dart';
import 'package:chitchat/features/business/screens/shop_checkout_screen.dart';
import 'package:chitchat/features/business/screens/demo_payment_screen.dart';
import 'package:chitchat/features/business/domain/shop_order.dart';
import 'package:chitchat/features/profile/data/profile_repository.dart';
import 'package:chitchat/features/profile/providers/display_name.dart';
import 'package:chitchat/features/settings/screens/chat_history_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => ProviderScope(
      overrides: [
        brandProvider.overrideWithValue(BrandConfig.business),
        currentUidProvider.overrideWithValue(null),
        isCompanionProvider.overrideWithValue(false),
        myPlanProvider.overrideWith((ref) => Stream.value(MyPlan.starter)),
        userProfileProvider.overrideWith((ref, uid) => Stream.value(null)),
        displayNameProvider.overrideWith((ref, uid) => 'Andre'),
      ],
      child: MaterialApp(home: child),
    );

Future<void> _at(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  const items = [ShopOrderItem(itemId: 'i1', name: 'Laptop', priceText: 'R8000', unitPrice: 8000, qty: 1)];
  for (final size in const [Size(390, 844), Size(1440, 900)]) {
    testWidgets('checkout lays out at ${size.width.toInt()} px', (t) async {
      await _at(t, size);
      await t.pumpWidget(_app(const ShopCheckoutScreen(sellerId: 's', items: items)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(ListView).first).width, lessThanOrEqualTo(680));
    });
    testWidgets('payment lays out at ${size.width.toInt()} px', (t) async {
      await _at(t, size);
      await t.pumpWidget(_app(const DemoPaymentScreen(sellerId: 's', sellerName: 'Andre', items: items)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(ListView).first).width, lessThanOrEqualTo(480));
    });
    testWidgets('plans lay out at ${size.width.toInt()} px', (t) async {
      await _at(t, size);
      await t.pumpWidget(_app(const SubscriptionScreen()));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.text('Growth'), findsOneWidget);
      if (size.width > 1000) {
        // Side by side: the three cards share a row.
        final a = t.getTopLeft(find.text('Starter'));
        final b = t.getTopLeft(find.text('Team'));
        expect((a.dy - b.dy).abs(), lessThan(4));
      }
    });
    testWidgets('chat history lays out at ${size.width.toInt()} px', (t) async {
      await _at(t, size);
      await t.pumpWidget(_app(const ChatHistoryScreen()));
      await t.pump();
      expect(t.takeException(), isNull);
      // Content stays at a readable width on wide screens.
      final w = t.getSize(find.byType(ListView)).width;
      expect(w, lessThanOrEqualTo(680));
    });
  }
}
