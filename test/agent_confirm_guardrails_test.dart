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
import 'package:trustpay/screens/escrow_screen.dart';
import 'package:trustpay/screens/marketplace_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/listings_service.dart';
import 'package:trustpay/services/listings_store.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

import 'agent_ui_test.dart'
    show FakeAuthService, FakeListingsStore, FakeOrdersService;

/// Gary 2026-12-18: agent-confirm step before payment +
/// floating guardrails (bounds / stale / jump pause).

const _thb = CurrencyRate(code: 'THB', buy: 157.59, sell: 159.56, decimals: 2);
const _usd = CurrencyRate(code: 'USD', buy: 5367, sell: 5434, decimals: 0);

RatesStore _rates({DateTime? updatedAt, bool isLive = true}) => RatesStore(
      initialRates: LiveRates(
        updatedAt: updatedAt ?? DateTime.now(),
        rates: const [_usd, _thb],
        isLive: isLive,
      ),
    );

Listing _listing({double? floor, double? ceiling, String mode = 'floating'}) =>
    Listing(
      id: 'l1',
      agentId: 'agent1',
      agentName: 'Test Agent',
      currency: 'THB',
      sellPrice: 620,
      buyPrice: 650,
      minAmount: 100,
      maxAmount: 100000,
      createdAt: DateTime(2026, 12, 18),
      pricingMode: mode,
      priceFloor: floor,
      priceCeiling: ceiling,
    );

class _RecordingOrders extends FakeOrdersService {
  final List<(String, String)> updates = [];
  @override
  Future<void> updateOrderStatus(String orderId, String status, {String? cancelReason}) async {
    updates.add((orderId, status));
  }
}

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
  setUpAll(_loadFonts);

  group('agent-confirm transitions', () {
    bool can(String from, String to, String uid, {bool admin = false}) =>
        OrdersService.canTransition(
          from: from,
          to: to,
          uid: uid,
          buyerId: 'buyer1',
          agentId: 'agent1',
          isAdmin: admin,
        );

    test('agent ONLY confirms/rejects (not admin, not buyer)', () {
      expect(can('pending_agent', 'pending_payment', 'agent1'), isTrue);
      // Gary 2026-12-18: admin must NOT confirm/reject.
      expect(can('pending_agent', 'pending_payment', 'x', admin: true),
          isFalse);
      expect(can('pending_agent', 'pending_payment', 'buyer1'), isFalse);
      expect(can('pending_agent', 'cancelled', 'agent1'), isTrue);
      expect(can('pending_agent', 'cancelled', 'buyer1'), isFalse);
      expect(can('pending_agent', 'cancelled', 'x', admin: true), isFalse);
      // Gary as agent on his own listing: uid == agentId works
      // even with the admin flag set.
      expect(can('pending_agent', 'pending_payment', 'agent1', admin: true),
          isTrue);
      expect(can('pending_agent', 'cancelled', 'agent1', admin: true),
          isTrue);
      expect(can('pending_agent', 'paid', 'buyer1'), isFalse);
      expect(can('pending_agent', 'completed', 'agent1'), isFalse);
      expect(can('pending_agent', 'completed', 'x', admin: true), isTrue);
    });

    test('new orders start pending_agent', () {
      expect(_listing().id, 'l1');
      final order = Order(
          listing: _listing(), direction: 'buy', amount: 620, payMmk: 101000);
      expect(order.status, 'pending_agent');
      expect(const L10n(true).orderStatus('pending_agent'),
          const L10n(true)('statusPendingAgent'));
    });
  });

  group('floating guardrails', () {
    test('bounds pause when effective price leaves range', () {
      expect(_listing(floor: 600, ceiling: 700).floatingPauseReason(_thb),
          isNull);
      // Sell ~620 below floor 630.
      expect(_listing(floor: 630).floatingPauseReason(_thb), 'bounds');
      // Buy ~650 above ceiling 640.
      expect(_listing(ceiling: 640).floatingPauseReason(_thb), 'bounds');
      // Fixed never pauses.
      expect(
          _listing(floor: 9999, mode: 'fixed').floatingPauseReason(_thb),
          isNull);
    });

    test('stale and jump pause floating only', () {
      expect(
          _listing().floatingPauseReason(_thb, referenceStale: true),
          'stale');
      expect(
          _listing().floatingPauseReason(_thb, referenceJumped: true),
          'jump');
      expect(
          _rates(updatedAt: DateTime.now().subtract(const Duration(hours: 3)))
              .referenceStale,
          isTrue);
      expect(_rates().referenceStale, isFalse);
      expect(_rates(isLive: false).referenceStale, isTrue);
    });

    test('wide display-unit bounds do not pause (Gary 100-1000000)', () {
      // THB bounds/prices are baht per 100,000 MMK (~620/650),
      // compared in that unit — not raw MMK-per-baht (~160).
      expect(_listing(floor: 100, ceiling: 1000000).floatingPauseReason(_thb),
          isNull);
      // Amount-like floor never contains the price: paused.
      expect(_listing(floor: 100000, ceiling: 1000000)
          .floatingPauseReason(_thb), 'bounds');
    });

    test('bounds round-trip and validation', () {
      final back =
          Listing.fromMap(_listing(floor: 600, ceiling: 700).toMap(),
              docId: 'l1');
      expect(back.priceFloor, 600);
      expect(back.priceCeiling, 700);
      bool ok(Listing l) => ListingsService.canCreateListing(
          listing: l, uid: 'agent1', isAgent: true, isAdmin: false);
      expect(ok(_listing(floor: 600, ceiling: 700)), isTrue);
      expect(ok(_listing(floor: 700, ceiling: 600)), isFalse);
      expect(ok(_listing(floor: 0)), isFalse);
      expect(ok(_listing(ceiling: -1)), isFalse);
    });
  });

  Order pendingOrder() => Order(
        listing: _listing(),
        direction: 'buy',
        amount: 620,
        payMmk: 101000,
        id: 'order1',
        buyerId: 'buyer1',
        agentId: 'agent1',
        status: 'pending_agent',
      );

  Widget escrowWrap(FakeAuthService auth, _RecordingOrders orders) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthService>.value(value: auth),
        Provider<OrdersService>.value(value: orders),
        ChangeNotifierProvider<RatesStore>.value(value: _rates()),
      ],
      child: MaterialApp(
        theme: TpTheme.light(),
        home: PushedEscrowScreen(
          l10n: const L10n(true),
          order: pendingOrder(),
          orderId: 'order1',
          myanmar: true,
          onLanguageChanged: (_) {},
        ),
      ),
    );
  }

  testWidgets('agent sees Confirm/Reject, confirm unlocks payment '
      '(golden, Myanmar 390)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final orders = _RecordingOrders();
    await tester.pumpWidget(escrowWrap(
        FakeAuthService(signedIn: true, role: 'agent', uidValue: 'agent1'),
        orders));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agentConfirmButton')), findsOneWidget);
    expect(find.byKey(const ValueKey('agentRejectButton')), findsOneWidget);
    expect(find.text(const L10n(true)('statusPendingAgent')), findsOneWidget);
    expect(
        find.textContaining('ငွေ မပေးချေပါနှင့်'), findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escrow_agent_confirm_my_390.png'),
    );
    await tester.tap(find.byKey(const ValueKey('agentConfirmButton')));
    await tester.pumpAndSettle();
    expect(orders.updates, [('order1', 'pending_payment')]);
    expect(find.byKey(const ValueKey('agentConfirmButton')), findsNothing);
    expect(find.text(const L10n(true)('statusPendingPayment')),
        findsOneWidget);
  });

  testWidgets('buyer sees no confirm buttons; agent reject cancels',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(escrowWrap(
        FakeAuthService(signedIn: true, uidValue: 'buyer1'),
        _RecordingOrders()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agentConfirmButton')), findsNothing);

    final orders = _RecordingOrders();
    await tester.pumpWidget(escrowWrap(
        FakeAuthService(signedIn: true, role: 'agent', uidValue: 'agent1'),
        orders));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agentRejectButton')));
    await tester.pumpAndSettle();
    expect(orders.updates, [('order1', 'cancelled')]);
    expect(find.byKey(const ValueKey('chatClosedLine')), findsOneWidget);
  });

  testWidgets('admin sees no Confirm/Reject, only Close; '
      'Gary-as-agent sees Confirm/Reject', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    // Admin (not the agent): no confirm/reject, Close stays.
    await tester.pumpWidget(escrowWrap(
        FakeAuthService(
            signedIn: true, role: 'admin', admin: true, uidValue: 'admin1'),
        _RecordingOrders()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agentConfirmButton')), findsNothing);
    expect(find.byKey(const ValueKey('agentRejectButton')), findsNothing);
    expect(find.byKey(const ValueKey('closeOrderButton')), findsOneWidget);
    // Gary is the agent on his own listing: buttons show.
    await tester.pumpWidget(escrowWrap(
        FakeAuthService(
            signedIn: true, role: 'admin', admin: true, uidValue: 'agent1'),
        _RecordingOrders()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agentConfirmButton')), findsOneWidget);
    expect(find.byKey(const ValueKey('agentRejectButton')), findsOneWidget);
  });

  testWidgets('marketplace paused floating listing is not orderable',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final store = FakeListingsStore()
      ..mine = [_listing(floor: 630)]; // sell 620 < floor -> paused
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
              value: FakeAuthService(signedIn: true, uidValue: 'buyer1')),
          ChangeNotifierProvider<ListingsStore>.value(value: store),
          ChangeNotifierProvider<RatesStore>.value(value: _rates()),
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
    expect(find.byKey(const ValueKey('listingPaused_l1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agentRow_l1')));
    await tester.pumpAndSettle();
    // No order sheet opened.
    expect(find.byKey(const ValueKey('orderConfirmButton')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('listing form bounds fields save (golden, Myanmar 390)',
      (tester) async {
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
          ChangeNotifierProvider<RatesStore>.value(value: _rates()),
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
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('listingPriceFloorField')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('listingPriceCeilingField')),
        findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '620');
    await tester.enterText(
        find.byKey(const ValueKey('listingBuyPriceField')), '650');
    await tester.enterText(
        find.byKey(const ValueKey('listingPriceFloorField')), '600');
    await tester.enterText(
        find.byKey(const ValueKey('listingPriceCeilingField')), '700');
    await tester.enterText(
        find.byKey(const ValueKey('listingMinAmountField')), '100');
    await tester.enterText(
        find.byKey(const ValueKey('listingMaxAmountField')), '100000');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/listing_form_bounds_my_390.png'),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('saveListingButton')));
    await tester.tap(find.byKey(const ValueKey('saveListingButton')));
    await tester.pumpAndSettle();
    expect(store.added, hasLength(1));
    expect(store.added.single.priceFloor, 600);
    expect(store.added.single.priceCeiling, 700);
  });

  Future<FakeListingsStore> openBoundsForm(WidgetTester tester) async {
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
          ChangeNotifierProvider<RatesStore>.value(value: _rates()),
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
    await tester.tap(find.widgetWithText(ChoiceChip, 'THB'));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('new THB listing gets wide default bounds in lakh unit',
      (tester) async {
    final store = await openBoundsForm(tester);
    final floor = tester.widget<TextField>(
        find.byKey(const ValueKey('listingPriceFloorField')));
    final ceiling = tester.widget<TextField>(
        find.byKey(const ValueKey('listingPriceCeilingField')));
    final floorValue = double.parse(floor.controller!.text.replaceAll(',', ''));
    final ceilingValue =
        double.parse(ceiling.controller!.text.replaceAll(',', ''));
    // Reference ~620 sell / ~650 buy: defaults contain both, wide.
    expect(floorValue, lessThan(620));
    expect(floorValue, greaterThan(400));
    expect(ceilingValue, greaterThan(650));
    expect(ceilingValue, lessThan(900));
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '600');
    await tester.enterText(
        find.byKey(const ValueKey('listingBuyPriceField')), '650');
    await tester.enterText(
        find.byKey(const ValueKey('listingMinAmountField')), '100');
    await tester.enterText(
        find.byKey(const ValueKey('listingMaxAmountField')), '100000');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('saveListingButton')));
    await tester.tap(find.byKey(const ValueKey('saveListingButton')));
    await tester.pumpAndSettle();
    expect(store.added, hasLength(1));
    expect(store.added.single.floatingPauseReason(_thb), isNull);
  });

  testWidgets('bounds excluding own prices are rejected, nothing saved',
      (tester) async {
    final store = await openBoundsForm(tester);
    await tester.enterText(
        find.byKey(const ValueKey('listingSellPriceField')), '600');
    await tester.enterText(
        find.byKey(const ValueKey('listingBuyPriceField')), '650');
    // Amount-like bounds: price 600/650 below floor 100,000.
    await tester.enterText(
        find.byKey(const ValueKey('listingPriceFloorField')), '100000');
    await tester.enterText(
        find.byKey(const ValueKey('listingPriceCeilingField')), '1000000');
    await tester.enterText(
        find.byKey(const ValueKey('listingMinAmountField')), '100');
    await tester.enterText(
        find.byKey(const ValueKey('listingMaxAmountField')), '100000');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('saveListingButton')));
    await tester.tap(find.byKey(const ValueKey('saveListingButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining(const L10n(true)('boundsContainError')),
        findsOneWidget);
    expect(store.added, isEmpty);
  });
}
