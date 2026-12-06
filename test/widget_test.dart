import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trustpay/main.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    // Tall viewport so the lazy ListViews build all children at once.
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
  }

  /// Posts one USD agent listing (margin 10, 10–1,000) and lands back
  /// on the Marketplace. In tests the live rate fetch fails, so the
  /// demo rates apply: USD buy ref 4,500, sell ref 4,480.
  Future<void> postTestListing(WidgetTester tester) async {
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('postListingButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('agentNameField')), 'Test Agent');
    await tester.tap(find.widgetWithText(ChoiceChip, 'USD'));
    await tester.enterText(find.byKey(const ValueKey('marginField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('minAmountField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('maxAmountField')), '1000');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('submitListingButton')));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'App loads with no demo data: Binance-style Marketplace, empty state',
      (tester) async {
    await pumpApp(tester);

    // Brand + home content.
    expect(find.text('TrustPay'), findsWidgets);
    expect(find.text('Advertise your business here'), findsOneWidget);
    expect(find.text('Tap to learn more'), findsOneWidget);

    // No fake merchant names, business names, or demo figures anywhere.
    for (final fake in [
      'Ko Aung',
      'Aung Trade Hub',
      'Moe Crypto',
      'Yangon FX',
      'Shwe Yadanar',
      'Shwe Mandalay Mobile',
      'Boosted Merchants',
      '454,500 MMK',
    ]) {
      expect(find.text(fake), findsNothing, reason: 'fake data: $fake');
    }

    // Bottom nav labels.
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Marketplace'), findsOneWidget);
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);

    // Marketplace: currency selector + Buy/Sell toggle + empty state.
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('postListingButton')), findsOneWidget);
    for (final code in ['USD', 'THB', 'KRW', 'MYR', 'SGD']) {
      expect(find.widgetWithText(ChoiceChip, code), findsOneWidget);
    }
    expect(find.text('Buy'), findsOneWidget);
    expect(find.text('Sell'), findsOneWidget);
    expect(find.text('No listings yet'), findsOneWidget);

    // Another currency with no listings is empty too.
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    expect(find.text('No listings yet'), findsOneWidget);

    // Orders tab without an order shows its empty state.
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(find.text('No order selected'), findsOneWidget);

    // Profile order history is empty.
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('No orders yet'), findsOneWidget);
  });

  testWidgets(
      'Post a two-way agent listing and see it in the USD list, both ways',
      (tester) async {
    await pumpApp(tester);
    await postTestListing(tester);

    // The listing is posted and visible in the USD list.
    expect(find.text('Listing posted!'), findsOneWidget);
    expect(find.text('Test Agent'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('10 – 1,000 USD'), findsOneWidget);
    expect(find.text('No listings yet'), findsNothing);

    // Buy tab (default): buyers pay the sell ref 4,480 minus 10.
    expect(find.text('1 USD = 4,470 MMK'), findsOneWidget);

    // Sell tab: sellers get the buy ref 4,500 minus 10.
    await tester.tap(find.text('Sell'));
    await tester.pumpAndSettle();
    expect(find.text('1 USD = 4,490 MMK'), findsOneWidget);
  });

  testWidgets('Order card math: Buy 10 USD = 44,700 + 447 fee = 45,147',
      (tester) async {
    await pumpApp(tester);
    await postTestListing(tester);

    // Tap the agent row to open the order card.
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();

    // Amount defaults to the listing's min (10 USD).
    // 10 x 4,470 = 44,700 + 1% fee (447) = 45,147 MMK total.
    expect(find.text('Buy USD'), findsOneWidget);
    expect(find.text('44,700 MMK'), findsOneWidget);
    expect(find.text('447 MMK'), findsOneWidget);
    expect(find.text('45,147 MMK'), findsOneWidget);
  });

  testWidgets(
      'Order card preview shows both rates before submitting a listing',
      (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('postListingButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('agentNameField')), 'Test Agent');
    await tester.enterText(find.byKey(const ValueKey('marginField')), '10');
    await tester.pumpAndSettle();

    // Buyers pay sell ref 4,480 − 10; sellers get buy ref 4,500 − 10.
    expect(find.text('1 USD = 4,470 MMK'), findsOneWidget);
    expect(find.text('1 USD = 4,490 MMK'), findsOneWidget);
  });

  testWidgets(
      'Confirm Buy opens the chat with Admin and the noti button works',
      (tester) async {
    await pumpApp(tester);
    await postTestListing(tester);

    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy USD'));
    await tester.pumpAndSettle();

    // Chat opens on the Orders tab with all three participants.
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Test Agent'), findsWidgets);
    expect(find.text('Admin Gary'), findsOneWidget);
    expect(
        find.text('Admin Gary will send the KPay number in this chat'),
        findsOneWidget);
    expect(find.textContaining('Order summary: Buy 10 USD'), findsOneWidget);
    expect(find.text('45,147 MMK'), findsWidgets);

    // Chat starts empty apart from the summary + admin lines.
    expect(find.text('Hello! I want to buy USD 100.'), findsNothing);

    // Noti button: tap -> confirmation + system message in chat.
    // First advance past the still-visible "Listing posted!"
    // SnackBar, or the noti SnackBar would queue behind it.
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(const ValueKey('notiButton')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('notiButton')));
    await tester.pumpAndSettle();
    expect(find.text('Notification sent to Admin & Agent'), findsOneWidget);
    expect(find.text('You notified Admin & Agent'), findsOneWidget);
  });
}
