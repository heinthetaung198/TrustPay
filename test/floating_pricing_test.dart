import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/rates.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/agent_dashboard_screen.dart';
import 'package:trustpay/screens/marketplace_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/listings_service.dart';
import 'package:trustpay/services/listings_store.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

import 'agent_ui_test.dart'
    show FakeAuthService, FakeListingsStore, FakeOrdersService;

/// Floating/fixed agent pricing (Gary 2026-12-18): agents choose
/// Fixed prices or Floating margins vs the reference rate so they
/// need not keep editing prices. THB lakh semantics: agent sell
/// price ~฿620 (baht buyer receives per 100,000 MMK), buy price
/// ~฿650 (baht seller gives).

// Raw cross chosen so the calibrated reference is 620/650
// (factors 1.005/1.033 since 2027-01-02).
const _thb = CurrencyRate(code: 'THB', buy: 158.94, sell: 162.10, decimals: 2);
const _usd = CurrencyRate(code: 'USD', buy: 5367, sell: 5434, decimals: 0);

RatesStore _seededRates() => RatesStore(
      initialRates: LiveRates(
        updatedAt: DateTime.now(),
        rates: const [_usd, _thb],
        isLive: true,
      ),
    );

Listing _listing({
  String currency = 'THB',
  String pricingMode = 'floating',
  double sellMarginPct = 0,
  double buyMarginPct = 0,
  double sellPrice = 620,
  double buyPrice = 650,
}) =>
    Listing(
      id: 'l1',
      agentId: 'agent1',
      agentName: 'Test Agent',
      currency: currency,
      sellPrice: sellPrice,
      buyPrice: buyPrice,
      minAmount: 100,
      maxAmount: 100000,
      createdAt: DateTime(2026, 12, 18),
      pricingMode: pricingMode,
      sellMarginPct: sellMarginPct,
      buyMarginPct: buyMarginPct,
    );

Future<void> _loadFonts() async {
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
    await _loadFonts();
  });

  group('floating effective prices', () {
    test('THB 0% margins = reference 620 sell / 650 buy', () {
      final l = _listing();
      expect(l.effectiveSellPrice(_thb), closeTo(620, 1));
      expect(l.effectiveBuyPrice(_thb), closeTo(650, 1));
    });

    test('THB margins apply to the displayed lakh number', () {
      final l = _listing(sellMarginPct: -1, buyMarginPct: 2);
      expect(l.effectiveSellPrice(_thb), closeTo(620 * 0.99, 1));
      expect(l.effectiveBuyPrice(_thb), closeTo(650 * 1.02, 1));
    });

    test('USD margins apply to per-unit MMK prices', () {
      final l = _listing(
          currency: 'USD', sellMarginPct: 1, buyMarginPct: -1);
      expect(l.effectiveSellPrice(_usd), closeTo(5430.2 * 1.01, 0.5));
      expect(l.effectiveBuyPrice(_usd), closeTo(5330 * 0.99, 0.5));
    });

    test('fixed and legacy listings ignore margins/reference', () {
      final fixed = _listing(
          pricingMode: 'fixed', sellMarginPct: 5, buyMarginPct: 5);
      expect(fixed.effectiveSellPrice(_thb), 620);
      expect(fixed.effectiveBuyPrice(_thb), 650);
      final legacy = Listing.fromMap({
        'agentId': 'a',
        'agentName': 'A',
        'currency': 'THB',
        'sellPrice': 640,
        'buyPrice': 630,
        'minAmount': 100,
        'maxAmount': 1000,
        'active': true,
      }, docId: 'x');
      expect(legacy.pricingMode, 'fixed');
      expect(legacy.effectiveSellPrice(_thb), 640);
    });

    test('order snapshot locks effective price as fixed', () {
      final locked = _listing(sellMarginPct: 1).withEffectivePrices(_thb);
      expect(locked.pricingMode, 'fixed');
      expect(locked.sellPrice, closeTo(620 * 1.01, 1));
      // A later reference move cannot change the locked price.
      const moved =
          CurrencyRate(code: 'THB', buy: 170, sell: 172, decimals: 2);
      expect(locked.effectiveSellPrice(moved), locked.sellPrice);
    });

    test('round-trip keeps mode and margins', () {
      final l = _listing(sellMarginPct: -0.5, buyMarginPct: 1.5);
      final back = Listing.fromMap(l.toMap(), docId: l.id);
      expect(back.pricingMode, 'floating');
      expect(back.sellMarginPct, -0.5);
      expect(back.buyMarginPct, 1.5);
    });

    test('price<->margin conversion round-trips (THB 600)', () {
      final m = marginPctForPrice(600, 620);
      expect(priceForMargin(m, 620), closeTo(600, 0.001));
      expect(marginPctForPrice(620, 620), 0);
      expect(priceForMargin(1, 620), closeTo(626.2, 0.001));
    });

    test('validation rejects bad mode / margins outside -10..10', () {
      bool ok(Listing l) => ListingsService.canCreateListing(
          listing: l, uid: 'agent1', isAgent: true, isAdmin: false);
      expect(ok(_listing()), isTrue);
      expect(ok(_listing(sellMarginPct: 10, buyMarginPct: -10)), isTrue);
      expect(ok(_listing(sellMarginPct: 10.1)), isFalse);
      expect(ok(_listing(buyMarginPct: -10.1)), isFalse);
      expect(ok(_listing(pricingMode: 'auto')), isFalse);
    });
  });

  Future<FakeListingsStore> openForm(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final store = FakeListingsStore();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
              value: FakeAuthService(
                  signedIn: true, role: 'agent', uidValue: 'agent1')),
          ChangeNotifierProvider<ListingsStore>.value(value: store),
          Provider<OrdersService>.value(value: FakeOrdersService()),
          ChangeNotifierProvider<RatesStore>.value(value: _seededRates()),
        ],
        child: MaterialApp(
          theme: TpTheme.light(),
          home: Scaffold(
            body: AgentDashboardScreen(
              l10n: const L10n(true),
              myanmar: true,
              onLanguageChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('newListingButton')));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('new listing defaults to Floating, THB preview 620/650 '
      '(golden, Myanmar 390)', (tester) async {
    await openForm(tester);
    // Floating is the default: price fields (agent types prices,
    // never %), no margin fields.
    expect(find.byKey(const ValueKey('pricingModeToggle')), findsOneWidget);
    expect(find.byKey(const ValueKey('listingSellPriceField')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('listingBuyPriceField')),
        findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '600');
    await tester.enterText(
        find.byKey(const ValueKey('listingBuyPriceField')), '650');
    await tester.pumpAndSettle();
    // Typed prices preview as-is.
    expect(find.text('100,000 MMK = ฿600'), findsOneWidget);
    expect(find.text('100,000 MMK = ฿650'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/listing_form_floating_my_390.png'),
    );
  });

  testWidgets('floating save stores mode, computed margins and prices',
      (tester) async {
    final store = await openForm(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '613.8');
    await tester.enterText(
        find.byKey(const ValueKey('listingBuyPriceField')), '663');
    await tester.enterText(
        find.byKey(const ValueKey('listingMinAmountField')), '100');
    await tester.enterText(
        find.byKey(const ValueKey('listingMaxAmountField')), '100000');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('saveListingButton')));
    await tester.tap(find.byKey(const ValueKey('saveListingButton')));
    await tester.pumpAndSettle();
    expect(store.added, hasLength(1));
    final saved = store.added.single;
    expect(saved.pricingMode, 'floating');
    expect(saved.sellMarginPct, closeTo(-1, 0.05));
    expect(saved.buyMarginPct, closeTo(2, 0.05));
    expect(saved.sellPrice, closeTo(613.8, 0.01));
    expect(saved.buyPrice, closeTo(663, 0.01));
  });

  testWidgets('price outside ±10% band shows allowed range, saves nothing',
      (tester) async {
    final store = await openForm(tester);
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '99999');
    await tester.enterText(
        find.byKey(const ValueKey('listingMinAmountField')), '10');
    await tester.enterText(
        find.byKey(const ValueKey('listingMaxAmountField')), '1000');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('saveListingButton')));
    await tester.tap(find.byKey(const ValueKey('saveListingButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining(const L10n(true)('priceAllowedRange')), findsOneWidget);
    expect(store.added, isEmpty);
  });

  testWidgets('marketplace shows floating effective price '
      '(golden, Myanmar 390)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final store = FakeListingsStore()..mine = [_listing(sellMarginPct: 1)];
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
              value: FakeAuthService(signedIn: true, role: 'agent')),
          ChangeNotifierProvider<ListingsStore>.value(value: store),
          ChangeNotifierProvider<RatesStore>.value(value: _seededRates()),
        ],
        child: MaterialApp(
          theme: TpTheme.light(),
          home: Scaffold(
            body: MarketplaceScreen(
              l10n: const L10n(true),
              myanmar: true,
              onLanguageChanged: (_) {},
              onOpenEscrow: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    // Sell margin +1%: 620 x 1.01 = ฿626 effective on Buy tab.
    expect(find.text('100,000 MMK = ฿626'), findsOneWidget);
    expect(find.textContaining(const L10n(true)('floatingPrice')),
        findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/marketplace_floating_my_390.png'),
    );
  });
}
