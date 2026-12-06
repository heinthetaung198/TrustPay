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
  /// (default sell 5,359 / buy 5,253, 10–1,000) and lands back
  /// on the Marketplace. In tests the live rate fetch fails, so
  /// the demo rates apply: USD buy ref 4,500, sell ref 4,480 —
  /// but the listing's prices are the agent's own and ignore
  /// the reference.
  Future<void> postTestListing(WidgetTester tester,
      {String sell = '5359', String buy = '5253'}) async {
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('postListingButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('agentNameField')), 'Test Agent');
    await tester.tap(find.widgetWithText(ChoiceChip, 'USD'));
    await tester.enterText(
        find.byKey(const ValueKey('sellPriceField')), sell);
    await tester.enterText(
        find.byKey(const ValueKey('buyPriceField')), buy);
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

  testWidgets(
      'Buy order card with MMK input: pay 54,126 = 53,590 exchanged + 536 fee, receive 10 USD',
      (tester) async {
    await pumpApp(tester);
    await postTestListing(tester);

    // Tap the agent row to open the order card.
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();

    // The Buy input takes MMK and defaults to the minimum MMK:
    // 10 USD x 5,359 x 1.01 = 54,125.9 -> 54,126 MMK.
    expect(find.textContaining('Min 54,126 MMK'), findsOneWidget);
    // Pay 54,126 -> 53,590 exchanged + 536 fee, receive 10 USD.
    expect(find.text('54,126 MMK'), findsOneWidget);
    expect(find.text('53,590 MMK'), findsOneWidget);
    expect(find.text('536 MMK'), findsOneWidget);
    expect(find.textContaining('10 USD'), findsOneWidget);
    expect(find.textContaining('Transfer 54,667 MMK'), findsOneWidget);
  });

  testWidgets(
      'Buy order card with MMK input: pay 100,000 = 99,010 exchanged + 990 fee, receive 18.51 USD',
      (tester) async {
    await pumpApp(tester);
    await postTestListing(tester, sell: '5348', buy: '5231');

    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();

    // Type the MMK Gary's example uses: 100,000 MMK to spend.
    await tester.enterText(
        find.byKey(const ValueKey('orderPayMmkField')), '100000');
    await tester.pumpAndSettle();

    // The input itself shows the thousands separator while
    // typing — "100000" becomes "100,000" in the box.
    final payField = tester.widget<TextField>(
        find.byKey(const ValueKey('orderPayMmkField')));
    expect(payField.controller!.text, '100,000');

    // 100,000 / 1.01 = 99,009.9 -> 99,010 exchanged; fee is the
    // 990 left over; 99,010 / 5,348 = 18.51 USD received.
    expect(find.text('100,000 MMK'), findsOneWidget);
    expect(find.text('99,010 MMK'), findsOneWidget);
    expect(find.text('990 MMK'), findsOneWidget);
    expect(find.textContaining('18.51 USD'), findsOneWidget);
    expect(find.textContaining('99,010 MMK worth'), findsOneWidget);
    // Gross-up: to get a full 100,000 MMK worth, transfer 101,000.
    expect(find.textContaining('Transfer 101,000 MMK'), findsOneWidget);
  });

  testWidgets(
      'Buy pay outside the MMK range shows an error and disables confirm',
      (tester) async {
    await pumpApp(tester);
    await postTestListing(tester, sell: '5348', buy: '5231');

    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();

    // Below the minimum MMK (54,015 for 10 USD at 5,348).
    await tester.enterText(
        find.byKey(const ValueKey('orderPayMmkField')), '1000');
    await tester.pumpAndSettle();
    expect(find.textContaining('between 54,015 and 5,401,480 MMK'),
        findsOneWidget);
    expect(
        tester
            .widget<ElevatedButton>(
                find.byKey(const ValueKey('orderConfirmButton')))
            .onPressed,
        isNull);

    // Above the maximum MMK.
    await tester.enterText(
        find.byKey(const ValueKey('orderPayMmkField')), '99999999');
    await tester.pumpAndSettle();
    expect(find.textContaining('between 54,015 and 5,401,480 MMK'),
        findsOneWidget);
    expect(
        tester
            .widget<ElevatedButton>(
                find.byKey(const ValueKey('orderConfirmButton')))
            .onPressed,
        isNull);

    // Back inside the range: the error clears and confirm works.
    await tester.enterText(
        find.byKey(const ValueKey('orderPayMmkField')), '100000');
    await tester.pumpAndSettle();
    expect(find.textContaining('between 54,015'), findsNothing);
    expect(
        tester
            .widget<ElevatedButton>(
                find.byKey(const ValueKey('orderConfirmButton')))
            .onPressed,
        isNotNull);
  });

  testWidgets(
      'Sell order card amount input shows thousands separators while typing',
      (tester) async {
    await pumpApp(tester);
    await postTestListing(tester);

    // Switch to the Sell tab and open the card.
    await tester.tap(find.text('Sell'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();

    // Type 1000 in the foreign-amount box: it shows "1,000"
    // while typing, and the breakdown still uses 1000.
    await tester.enterText(
        find.byKey(const ValueKey('orderAmountField')), '1000');
    await tester.pumpAndSettle();
    final amountField = tester.widget<TextField>(
        find.byKey(const ValueKey('orderAmountField')));
    expect(amountField.controller!.text, '1,000');

    // 1000 USD x 5,253 = 5,253,000 exchanged; fee 52,530;
    // net total 5,200,470 MMK received.
    expect(find.text('5,253,000 MMK'), findsOneWidget);
    expect(find.text('52,530 MMK'), findsOneWidget);
    expect(find.text('5,200,470 MMK'), findsOneWidget);
    // The net total is labelled as what the user receives.
    expect(find.text('Total you will receive'), findsOneWidget);
    expect(find.text('Exchange value'), findsOneWidget);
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
    // The Monetized tile label fits on one line now (the old
    // "Monetized အကောင့်များ" split the Myanmar word in two).
    expect(find.text('Monetized အကောင့်'), findsOneWidget);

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
      'Myanmar THB Sell-tab listing row at 390px: rate in full (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);
    await postThbListingMyanmar(tester);

    // Switch to the THB currency tab, then the Sell tab.
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ရောင်း'));
    await tester.pumpAndSettle();

    // The Sell-tab row must show the agent's buy price in full —
    // Gary reported it clipped to "100000MMK = 6" on his phone.
    expect(tester.takeException(), isNull);
    expect(find.text('100,000 MMK = ฿630'), findsOneWidget);
    expect(find.text('အော်ဒါ 0'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/sellrow_thb_my_390.png'),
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
    // money rows in full. Buy takes MMK now: default pay is the
    // minimum MMK (10 THB x 156.25 x 1.01 = 1,579), exchanging
    // 1,563 MMK for 10 THB.
    expect(tester.takeException(), isNull);
    expect(find.text('100,000 MMK = ฿640'), findsWidgets);
    expect(find.text('သင် ပေးရမည်'), findsOneWidget);
    expect(find.text('သင် ရရှိမည်'), findsOneWidget);
    expect(find.text('1,579 MMK'), findsOneWidget);
    expect(find.text('1,563 MMK'), findsOneWidget);
    expect(find.textContaining('10 THB'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ordercard_thb_my_390.png'),
    );
  });

  testWidgets(
      'Myanmar THB Buy-tab listing row at 390px: rate in full (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);
    await postThbListingMyanmar(tester);

    // Switch to the THB currency tab; the Buy tab is the default.
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();

    // The Buy-tab row must show the agent's sell price in full —
    // same component as the Sell tab, which clipped to
    // "100,000 MMK = ฿6…" before the fix.
    expect(tester.takeException(), isNull);
    expect(find.text('100,000 MMK = ฿640'), findsOneWidget);
    expect(find.text('အော်ဒါ 0'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/buyrow_thb_my_390.png'),
    );
  });

  testWidgets(
      'Myanmar THB Sell order card at 390px: rate and money rows in full (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);
    await postThbListingMyanmar(tester);

    // Switch to the THB currency tab, then the Sell tab.
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ရောင်း'));
    await tester.pumpAndSettle();

    // Open the Sell order card for the THB listing.
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();

    // No layout overflow, and the Sell card shows its rate and
    // money rows in full: 10 THB x 158.73 = 1,587 MMK, fee 16,
    // total 1,571 MMK received. The gross row is labelled
    // "လဲလှယ်မည့် တန်ဖိုး" (exchange value) — the old
    // "သင် ရရှိမည်" showed this pre-fee amount as if it were
    // the payout — and the net total is "သင် ရရှိမည့် စုစုပေါင်း".
    expect(tester.takeException(), isNull);
    expect(find.text('100,000 MMK = ฿630'), findsWidgets);
    expect(find.text('လဲလှယ်မည့် တန်ဖိုး'), findsOneWidget);
    expect(find.text('သင် ရရှိမည့် စုစုပေါင်း'), findsOneWidget);
    expect(find.text('သင် ရရှိမည်'), findsNothing);
    expect(find.text('1,587 MMK'), findsOneWidget);
    expect(find.text('16 MMK'), findsOneWidget);
    expect(find.text('1,571 MMK'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/sellcard_thb_my_390.png'),
    );
  });
}
