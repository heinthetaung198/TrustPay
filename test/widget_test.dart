import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trustpay/main.dart';

/// Loads the real fonts (Roboto + Noto Sans Myanmar + MaterialIcons)
/// from this VM so golden tests measure text like a real phone.
/// Only used by the rate-card golden test below.
Future<void> _loadGoldenFonts() async {
  Future<void> load(String family, String path) async {
    final bytes = await File(path).readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  const m = '/home/hatch/flutter/bin/cache/artifacts/material_fonts';
  await load('Roboto', '$m/Roboto-Regular.ttf');
  await load('Roboto', '$m/Roboto-Medium.ttf');
  await load('Roboto', '$m/Roboto-Bold.ttf');
  await load('Noto Sans Myanmar',
      '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Regular.ttf');
  await load('Noto Sans Myanmar',
      '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Bold.ttf');
  await load('MaterialIcons', '$m/MaterialIcons-Regular.otf');
}

void main() {
  // Fonts for the golden test: loaded ONCE in setUpAll, NOT inside a
  // testWidgets body — awaiting FontLoader.load() inside testWidgets
  // hangs forever in the flutter_tester on this VM (verified
  // 2026-12-06: plain test + setUpAll load fine in seconds, the
  // same load inside testWidgets never returns).
  setUpAll(() async {
    await _loadGoldenFonts();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    // Tall viewport so the lazy ListViews build all children at once.
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
  }

  /// Posts one USD agent listing with the agent's OWN prices
  /// (sell 5,359 / buy 5,253, 10–1,000) and lands back on the
  /// Marketplace. In tests the live rate fetch fails, so the demo
  /// rates apply: USD buy ref 4,500, sell ref 4,480 — but the
  /// listing's prices are the agent's own and ignore the reference.
  Future<void> postTestListing(WidgetTester tester) async {
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('postListingButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('agentNameField')), 'Test Agent');
    await tester.tap(find.widgetWithText(ChoiceChip, 'USD'));
    await tester.enterText(
        find.byKey(const ValueKey('sellPriceField')), '5359');
    await tester.enterText(
        find.byKey(const ValueKey('buyPriceField')), '5253');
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

    // No margin wording anywhere in the app anymore.
    expect(find.textContaining('Margin'), findsNothing);
    expect(find.textContaining('margin'), findsNothing);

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
      'Post an agent listing with own prices and see it in the USD list, both ways',
      (tester) async {
    await pumpApp(tester);
    await postTestListing(tester);

    // The listing is posted and visible in the USD list.
    expect(find.text('Listing posted!'), findsOneWidget);
    expect(find.text('Test Agent'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('10 – 1,000 USD'), findsOneWidget);
    expect(find.text('No listings yet'), findsNothing);

    // Buy tab (default): buyers pay the agent's own sell price.
    expect(find.text('1 USD = 5,359 MMK'), findsOneWidget);

    // Sell tab: sellers get the agent's own buy price.
    await tester.tap(find.text('Sell'));
    await tester.pumpAndSettle();
    expect(find.text('1 USD = 5,253 MMK'), findsOneWidget);
  });

  testWidgets('Order card math: Buy 10 USD = 53,590 + 536 fee = 54,126',
      (tester) async {
    await pumpApp(tester);
    await postTestListing(tester);

    // Tap the agent row to open the order card.
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();

    // Amount defaults to the listing's min (10 USD).
    // 10 x 5,359 = 53,590 + 1% fee (536) = 54,126 MMK total.
    expect(find.text('Buy USD'), findsOneWidget);
    expect(find.text('53,590 MMK'), findsOneWidget);
    expect(find.text('536 MMK'), findsOneWidget);
    expect(find.text('54,126 MMK'), findsOneWidget);
  });

  testWidgets(
      'Form preview shows the agent\u2019s two typed prices, and a sell price above the reference is accepted',
      (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('postListingButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('agentNameField')), 'Test Agent');
    // Sell 6,000 is ABOVE the demo reference sell (4,480) — the
    // form must accept it with no error (Gary's key demand).
    await tester.enterText(
        find.byKey(const ValueKey('sellPriceField')), '6000');
    await tester.enterText(
        find.byKey(const ValueKey('buyPriceField')), '5253');
    await tester.pumpAndSettle();

    // Preview shows the agent's own prices in user terms.
    expect(find.text('1 USD = 6,000 MMK'), findsOneWidget);
    expect(find.text('1 USD = 5,253 MMK'), findsOneWidget);
    // The reference is shown only as a guide, never as an error.
    expect(find.textContaining('less than the reference'), findsNothing);
    expect(find.textContaining('Margin'), findsNothing);

    // Submitting works — no margin error blocks it.
    await tester.enterText(
        find.byKey(const ValueKey('minAmountField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('maxAmountField')), '1000');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('submitListingButton')));
    await tester.pumpAndSettle();
    expect(find.text('Listing posted!'), findsOneWidget);
    expect(find.text('1 USD = 6,000 MMK'), findsOneWidget);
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
    expect(find.text('54,126 MMK'), findsWidgets);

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

  testWidgets(
      'Rate card at 390px: all five rows show MMK, no overflow (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();

    // No layout overflow anywhere on the Home screen.
    expect(tester.takeException(), isNull);

    // Demo rates in tests: USD 4,500/4,480, THB ฿755/฿759,
    // KRW 3.412/3.397, MYR 1,075.0/1,070.3, SGD 3,474.1/3,458.6.
    // Every row shows MMK (THB quotes in baht, MMK in its label).
    expect(find.text('4,500 MMK'), findsOneWidget);
    expect(find.text('4,480 MMK'), findsOneWidget);
    expect(find.text('฿755'), findsOneWidget);
    expect(find.text('฿759'), findsOneWidget);
    expect(find.text('100,000 MMK ='), findsOneWidget);
    expect(find.text('3.412 MMK'), findsOneWidget);
    expect(find.text('3.397 MMK'), findsOneWidget);
    expect(find.text('1,075.0 MMK'), findsOneWidget);
    expect(find.text('1,070.3 MMK'), findsOneWidget);
    expect(find.text('3,474.1 MMK'), findsOneWidget);
    expect(find.text('3,458.6 MMK'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ratecard_390.png'),
    );
  });

  testWidgets(
      'Rate card at 390px with larger system font (1.3x): still no overflow',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    });
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();

    // No layout overflow even with a larger system font, and every
    // row's values are still present in full.
    expect(tester.takeException(), isNull);
    expect(find.text('4,500 MMK'), findsOneWidget);
    expect(find.text('4,480 MMK'), findsOneWidget);
    expect(find.text('฿755'), findsOneWidget);
    expect(find.text('฿759'), findsOneWidget);
    expect(find.text('1,075.0 MMK'), findsOneWidget);
    expect(find.text('3,474.1 MMK'), findsOneWidget);
  });

  /// Switches the app to Myanmar via the AppBar language toggle.
  Future<void> switchToMyanmar(WidgetTester tester) async {
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text('ငွေလဲနှုန်း'), findsOneWidget);
  }

  /// Posts one THB agent listing (sell 640 / buy 630 baht per
  /// 100,000 MMK, 10–1,000) while the app is in Myanmar.
  Future<void> postThbListingMyanmar(WidgetTester tester) async {
    await tester.tap(find.text('ဈေးကွက်'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('postListingButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('agentNameField')), 'Test Agent');
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.enterText(
        find.byKey(const ValueKey('sellPriceField')), '640');
    await tester.enterText(
        find.byKey(const ValueKey('buyPriceField')), '630');
    await tester.enterText(
        find.byKey(const ValueKey('minAmountField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('maxAmountField')), '1000');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('submitListingButton')));
    await tester.pumpAndSettle();
  }

  testWidgets('Myanmar Home at 390px: rate card, no overflow (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);

    // No layout overflow anywhere on the Myanmar Home screen.
    expect(tester.takeException(), isNull);

    // Rate card in full: THB row quotes baht per 100,000 MMK,
    // the rest quote MMK per 1 unit.
    expect(find.text('100,000 MMK ='), findsOneWidget);
    expect(find.text('ဝယ်'), findsWidgets);
    expect(find.text('ရောင်း'), findsWidgets);
    expect(find.text('4,500 MMK'), findsOneWidget);
    expect(find.text('4,480 MMK'), findsOneWidget);
    expect(find.text('฿755'), findsOneWidget);
    expect(find.text('฿759'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home_my_390.png'),
    );
  });

  testWidgets(
      'Myanmar Marketplace at 390px: post button glyphs in full (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);

    await tester.tap(find.text('ဈေးကွက်'));
    await tester.pumpAndSettle();

    // No layout overflow, and the post-listing button label is
    // present in full.
    expect(tester.takeException(), isNull);
    expect(find.text('Listing တင်ရန်'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/marketplace_my_390.png'),
    );
  });

  testWidgets(
      'Myanmar post form (THB) at 390px: preview values in full, no overflow (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);

    await tester.tap(find.text('ဈေးကွက်'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('postListingButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('agentNameField')), 'Test Agent');
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.enterText(
        find.byKey(const ValueKey('sellPriceField')), '640');
    await tester.enterText(
        find.byKey(const ValueKey('buyPriceField')), '630');
    await tester.pumpAndSettle();

    // No layout overflow on the form, and the preview rows show
    // the agent's two prices in full — never cut mid-number.
    expect(tester.takeException(), isNull);
    expect(find.text('100,000 MMK = ฿640'), findsOneWidget);
    expect(find.text('100,000 MMK = ฿630'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/postform_thb_my_390.png'),
    );
  });

  testWidgets(
      'Myanmar THB order card at 390px: money rows in full, no overflow (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);
    await postThbListingMyanmar(tester);

    // The Marketplace still shows USD after posting — switch to
    // the THB currency tab to see the THB listing.
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();

    // Open the order card for the THB listing.
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();

    // No layout overflow, and the order card shows its rate and
    // money rows in full.
    expect(tester.takeException(), isNull);
    expect(find.text('100,000 MMK = ฿640'), findsWidgets);
    expect(find.text('သင် ပေးရမည်'), findsOneWidget);
    expect(find.text('စုစုပေါင်း'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ordercard_thb_my_390.png'),
    );
  });
}
