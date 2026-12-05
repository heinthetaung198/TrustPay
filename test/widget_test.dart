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

  testWidgets('App loads with no demo data: empty Marketplace, ad placeholder',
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

    // Marketplace is empty.
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    expect(find.text('No listings yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('postListingButton')), findsOneWidget);

    // Orders tab without a listing shows its empty state.
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(find.text('No order selected'), findsOneWidget);

    // Profile order history is empty.
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('No orders yet'), findsOneWidget);
  });

  testWidgets(
      'Post a listing with a margin and see it in the Marketplace',
      (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('postListingButton')));
    await tester.pumpAndSettle();

    // Form fields. In tests the live rate fetch fails, so the demo
    // rates apply: USD sell ref is 4,480.
    await tester.enterText(
        find.byKey(const ValueKey('merchantNameField')), 'Test Merchant');
    await tester.tap(find.widgetWithText(ChoiceChip, 'USD'));
    await tester.enterText(
        find.byKey(const ValueKey('marginField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('minAmountField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('maxAmountField')), '1000');
    await tester.pumpAndSettle();

    // Live preview: reference 4,480 minus margin 10 = rate 4,470.
    expect(find.text('1 USD = 4,470 MMK'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('submitListingButton')));
    await tester.pumpAndSettle();

    // Back on the Marketplace: the listing is posted and visible.
    expect(find.text('Listing posted!'), findsOneWidget);
    expect(find.text('Test Merchant'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('1 USD = 4,470 MMK'), findsOneWidget);
    expect(find.text('10 – 1,000 USD'), findsOneWidget);
    expect(find.text('No listings yet'), findsNothing);
  });

  testWidgets('Escrow from a listing: total = amount x rate + 1% fee',
      (tester) async {
    await pumpApp(tester);

    // Post the same listing as the previous test.
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('postListingButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('merchantNameField')), 'Test Merchant');
    await tester.enterText(
        find.byKey(const ValueKey('marginField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('minAmountField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('maxAmountField')), '1000');
    await tester.tap(find.byKey(const ValueKey('submitListingButton')));
    await tester.pumpAndSettle();

    // Open escrow from the listing (merchant sells -> customer buys).
    await tester.tap(find.text('Buy'));
    await tester.pumpAndSettle();

    // Default amount is the listing's min (10 USD).
    // 10 x 4,470 = 44,700 + 1% fee (447) = 45,147 MMK total.
    expect(find.text('Test Merchant'), findsWidgets);
    expect(find.text('1 USD = 4,470 MMK'), findsWidgets);
    expect(find.text('45,147 MMK'), findsWidgets);
    expect(find.textContaining('Order summary: 10 USD'), findsOneWidget);

    // Chat starts empty apart from the order-summary system line.
    expect(find.text('Hello! I want to buy USD 100.'), findsNothing);
  });
}
