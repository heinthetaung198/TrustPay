import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/agent_dashboard_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/listings_store.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

import 'agent_ui_test.dart'
    show FakeAuthService, FakeListingsStore, FakeOrdersService;

/// Listing form sheet (Agent Dashboard → New listing) at 390px.
///
/// Regression test for Gary's 2026-12-08 report: the form looked
/// completely blank — the sheet had lost the earlier full-screen
/// post form's content (live preview, price hints, currency
/// flags) and was not scrollable, so with the keyboard open the
/// save button could be cut off. The sheet now shows all fields
/// plus the live preview, and scrolls.
///
/// Fonts are loaded ONCE in setUpAll, never inside a testWidgets
/// body (FontLoader.load() inside testWidgets hangs forever on
/// this VM — see widget_test.dart).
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
  setUpAll(() async {
    await _loadGoldenFonts();
  });

  Future<void> openForm(WidgetTester tester, {bool myanmar = false}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
              value: FakeAuthService(signedIn: true, role: 'agent')),
          ChangeNotifierProvider<ListingsStore>.value(
              value: FakeListingsStore()),
          Provider<OrdersService>.value(value: FakeOrdersService()),
          ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
        ],
        child: MaterialApp(
          // The real app theme (incl. the Noto Sans Myanmar
          // fallback) so Myanmar measures like on a phone.
          theme: TpTheme.light(),
          home: Scaffold(
            body: AgentDashboardScreen(
              l10n: L10n(myanmar),
              myanmar: myanmar,
              onLanguageChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('newListingButton')));
    await tester.pumpAndSettle();
  }

  Future<void> fillPrices(WidgetTester tester,
      {bool myanmar = false}) async {
    // New listings default to Floating; these tests exercise the
    // Fixed price fields.
    await tester.tap(find.text(myanmar ? 'ဈေးအသေ' : 'Fixed'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '6000');
    await tester.enterText(
        find.byKey(const ValueKey('listingBuyPriceField')), '5253');
    await tester.enterText(
        find.byKey(const ValueKey('listingMinAmountField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('listingMaxAmountField')), '1000');
    await tester.pumpAndSettle();
  }

  testWidgets('form shows all fields, hints and the live preview',
      (tester) async {
    await openForm(tester);
    final l10n = const L10n(false);
    // New listings default to Floating: price fields present.
    expect(find.byKey(const ValueKey('pricingModeToggle')), findsOneWidget);
    expect(find.byKey(const ValueKey('listingSellPriceField')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('listingBuyPriceField')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('listingMinAmountField')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('listingMaxAmountField')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('saveListingButton')), findsOneWidget);
    // Currency chips carry their flags (as in the earlier form).
    expect(find.text('🇺🇸'), findsOneWidget);
    // Price hints show the reference price for each side.
    expect(find.text('e.g. 4,477'), findsOneWidget);
    expect(find.text('e.g. 4,469'), findsOneWidget);
    // The live preview box: reference rate + what each side pays.
    expect(find.text(l10n('referenceRate')), findsOneWidget);
    expect(find.text(l10n('buyersPayYou')), findsOneWidget);
    expect(find.text(l10n('sellersGetFromYou')), findsOneWidget);
    expect(find.text(l10n('referenceGuide')), findsOneWidget);
    // The close X is the app's blue, like the AppBar back arrows.
    final close = tester.widget<IconButton>(
        find.byKey(const ValueKey('listingFormCloseButton')));
    expect((close.icon as Icon).color, const Color(0xFF1565D8));
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview follows the typed prices', (tester) async {
    await openForm(tester);
    await fillPrices(tester);
    // Demo display reference USD buy 4,469 / sell 4,477; the agent's own
    // prices are shown in user terms, guide only.
    expect(find.text('1 USD = 6,000 MMK'), findsOneWidget);
    expect(find.text('1 USD = 5,253 MMK'), findsOneWidget);
    expect(find.text('Buy 4,469 · Sell 4,477'), findsOneWidget);
  });

  testWidgets('floating price entry previews typed THB price, '
      'out-of-band shows allowed range', (tester) async {
    await openForm(tester, myanmar: true);
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    // Gary 2027-01-01: agent types price 600, never a %.
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '740');
    await tester.enterText(
        find.byKey(const ValueKey('listingBuyPriceField')), '760');
    await tester.pumpAndSettle();
    expect(find.text('100,000 MMK = ฿740'), findsOneWidget);
    expect(find.textContaining('Order ပမာဏ'), findsWidgets);
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '9999');
    await tester.pumpAndSettle();
    expect(find.textContaining('ခွင့်ပြုဈေး'), findsOneWidget);
    expect(find.textContaining('9,999'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('floating form Myanmar 390px (golden)', (tester) async {
    await openForm(tester, myanmar: true);
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '740');
    await tester.enterText(
        find.byKey(const ValueKey('listingBuyPriceField')), '760');
    await tester.pumpAndSettle();
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/listing_form_floating_price_my_390.png'),
    );
  });

  testWidgets('form at 390px (golden, EN)', (tester) async {
    await openForm(tester);
    await fillPrices(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/listing_form_390.png'),
    );
  });

  testWidgets('form at 390px (golden, Myanmar)', (tester) async {
    await openForm(tester, myanmar: true);
    await fillPrices(tester, myanmar: true);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/listing_form_my_390.png'),
    );
  });
}
