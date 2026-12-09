import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/main.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/escrow_screen.dart';
import 'package:trustpay/services/listings_store.dart';
import 'package:trustpay/services/orders_service.dart';

/// Regression tests for Gary's report (2026-12-09): after
/// confirming an order on the Marketplace, the app must land the
/// user directly IN the escrow chat — the chat messages AND the
/// message input immediately visible without scrolling, at 390px
/// phone width — and the escrow card's numbers are locked to the
/// order's fixed values (no editable amount field).
///
/// Two real causes were found (the fresh landing already showed
/// the input — input rect y 367-415 at 390x844):
///  (a) _openEscrow awaited the Firestore createOrder before
///      switching tabs, so the user sat on the Marketplace with
///      no feedback for the network round-trip. Fixed: land
///      immediately with the local order, persist in the
///      background.
///  (b) the Orders ListView kept its scroll position across
///      orders (IndexedStack), so a repeat order landed
///      mid-screen. Fixed: a fresh EscrowScreen key per landing
///      (+ scroll reset on a new order).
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

class _FakeOrdersService implements OrdersService {
  final List<String> paidIds = [];

  @override
  Future<String> createOrder(Order order) async => 'order1';

  @override
  Stream<List<Order>> watchOrdersForBuyer(String uid) =>
      Stream.value(const []);

  @override
  Stream<List<Order>> watchOrdersForAgent(String uid) =>
      Stream.value(const []);

  @override
  Future<void> updateOrderStatus(String orderId, String status) async {
    if (status == 'paid') paidIds.add(orderId);
  }
}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  Future<void> pumpApp(WidgetTester tester, {bool myanmar = false}) async {
    // Real-phone viewport: 390x844 logical.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(TrustPayApp(initialMyanmar: myanmar));
    await tester.pumpAndSettle();
  }

  Future<void> seedTestListing(WidgetTester tester,
      {required String marketplaceLabel}) async {
    await tester.tap(find.text(marketplaceLabel));
    await tester.pumpAndSettle();
    final store = Provider.of<ListingsStore>(
        tester.element(find.byType(MaterialApp)),
        listen: false);
    await store.addListing(Listing(
      id: 'test-listing-usd',
      agentId: 'test-agent',
      agentName: 'Test Agent',
      currency: 'USD',
      sellPrice: 5359,
      buyPrice: 5253,
      minAmount: 10,
      maxAmount: 1000,
      createdAt: DateTime.now(),
    ));
    await tester.pumpAndSettle();
  }

  /// Confirm the default Buy order (10 USD) and land on Orders.
  Future<void> confirmBuy(WidgetTester tester) async {
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy USD'));
    await tester.pumpAndSettle();
  }

  /// The chat input must be fully on screen without scrolling.
  void expectInputOnScreen(WidgetTester tester, String hint) {
    final input = find.widgetWithText(TextField, hint);
    expect(input, findsOneWidget);
    final rect = tester.getRect(input);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(844),
        reason: 'chat input bottom ${rect.bottom} is below the 844px '
            'fold — user must scroll to reach the chat input');
  }

  testWidgets('chat input visible right after confirming a Buy order',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester, marketplaceLabel: 'Marketplace');
    await confirmBuy(tester);

    // Landed on the Orders tab, in the chat.
    expect(find.text('Chat & Escrow'), findsOneWidget);
    expect(find.textContaining('Order summary: Buy 10 USD'),
        findsOneWidget);
    expectInputOnScreen(tester, 'Type a message…');
  });

  testWidgets('chat input visible right after confirming (Myanmar)',
      (tester) async {
    await pumpApp(tester, myanmar: true);
    await seedTestListing(tester, marketplaceLabel: 'ဈေးကွက်');
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ဝယ် USD'));
    await tester.pumpAndSettle();

    expect(find.text('ချက်နှင့် Escrow'), findsOneWidget);
    expect(find.textContaining('အော်ဒါအကျဉ်းချုပ်'), findsOneWidget);
    expectInputOnScreen(tester, 'စာရိုက်ပါ…');
  });

  testWidgets(
      'second order lands at the chat top even after scrolling down',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester, marketplaceLabel: 'Marketplace');
    await confirmBuy(tester);
    expectInputOnScreen(tester, 'Type a message…');

    // The user scrolls down to the payment panel to pay (as a
    // real user must — the escrow card sits below the chat).
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();

    // Back to Marketplace, place ANOTHER order with identical
    // content: the landing must still be at the chat top, not
    // at the retained scroll offset.
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    await confirmBuy(tester);

    final titleRect = tester.getRect(find.text('Chat & Escrow'));
    expect(titleRect.top, greaterThanOrEqualTo(0),
        reason: 'chat title is scrolled off the top after a repeat '
            'order — user lands mid-screen, not in the chat');
    expectInputOnScreen(tester, 'Type a message…');
  });

  testWidgets('landed chat at 390px (golden)', (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester, marketplaceLabel: 'Marketplace');
    await confirmBuy(tester);
    expectInputOnScreen(tester, 'Type a message…');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escrow_chat_landing_390.png'),
    );
  });

  testWidgets('landed chat at 390px, Myanmar (golden)', (tester) async {
    await pumpApp(tester, myanmar: true);
    await seedTestListing(tester, marketplaceLabel: 'ဈေးကွက်');
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ဝယ် USD'));
    await tester.pumpAndSettle();
    expectInputOnScreen(tester, 'စာရိုက်ပါ…');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escrow_chat_landing_my_390.png'),
    );
  });

  testWidgets('order id arriving later does not reset chat or paid state',
      (tester) async {
    final orders = _FakeOrdersService();
    final listing = Listing(
      id: 'test-listing-usd',
      agentId: 'test-agent',
      agentName: 'Test Agent',
      currency: 'USD',
      sellPrice: 5359,
      buyPrice: 5253,
      minAmount: 10,
      maxAmount: 1000,
      createdAt: DateTime.now(),
    );
    final order =
        Order(listing: listing, direction: 'buy', amount: 10, payMmk: 54126);
    Widget wrap(EscrowScreen screen) => MultiProvider(
          providers: [
            ChangeNotifierProvider<RatesStore>(
                create: (_) => RatesStore()),
            Provider<OrdersService>.value(value: orders),
          ],
          child: MaterialApp(home: Scaffold(body: screen)),
        );

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(wrap(
        EscrowScreen(l10n: const L10n(false), order: order)));
    await tester.pumpAndSettle();

    // Type a message and pay while still local-only (no id yet).
    await tester.enterText(
        find.widgetWithText(TextField, 'Type a message…'), 'hello agent');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('hello agent'), findsOneWidget);
    await tester.tap(find.text('Pay to Escrow'));
    await tester.pumpAndSettle();
    // The Pay button itself (not the timeline step, which shares
    // the label) now shows the paid state.
    expect(
        find.descendant(
            of: find.byType(ElevatedButton),
            matching: find.text('Escrow confirmed')),
        findsOneWidget);

    // The background persist finishes: same order, now with an id.
    await tester.pumpWidget(wrap(EscrowScreen(
        l10n: const L10n(false), order: order, orderId: 'order1')));
    await tester.pumpAndSettle();

    // Nothing reset: the typed message and the paid state survive,
    // and the payment was recorded on the shared order.
    expect(find.text('hello agent'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(ElevatedButton),
            matching: find.text('Escrow confirmed')),
        findsOneWidget);
    expect(orders.paidIds, ['order1']);
  });

  testWidgets('escrow card (Buy) locks the amount: read-only fixed numbers',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester, marketplaceLabel: 'Marketplace');
    await confirmBuy(tester);

    // The escrow card sits below the chat but inside the
    // ListView's cache extent, so its rows are built without
    // scrolling. No editable amount field anywhere on the screen
    // — the only TextField left is the chat input.
    expect(find.byKey(const ValueKey('escrowAmountField')), findsNothing);
    expect(find.byType(TextField), findsOneWidget);

    // Fixed numbers: pay 54,126 (amount row + total row),
    // fee 536, receive 10 USD, range hint kept.
    expect(find.text('54,126 MMK'), findsWidgets);
    expect(find.text('536 MMK'), findsOneWidget);
    expect(find.text('10 USD'), findsOneWidget);
    expect(find.textContaining('Min 54,126 MMK'), findsOneWidget);
    expect(find.text('Pay to Escrow'), findsOneWidget);
  });

  testWidgets('escrow card (Sell) locks the amount: read-only fixed numbers',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester, marketplaceLabel: 'Marketplace');

    // Switch to the Sell tab and confirm a 1,000 USD sell order.
    await tester.tap(find.text('Sell'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('orderAmountField')), '1000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sell USD'));
    await tester.pumpAndSettle();

    // No editable amount field; only the chat input is a TextField.
    expect(find.byKey(const ValueKey('escrowAmountField')), findsNothing);
    expect(find.byType(TextField), findsOneWidget);

    // Fixed numbers: sell 1,000 USD, fee 52,530, net 5,200,470
    // MMK received; the range hint is kept. (The gross exchange
    // value is not a row on the Sell card — only the net total.)
    expect(find.text('1,000 USD'), findsOneWidget);
    expect(find.text('52,530 MMK'), findsOneWidget);
    expect(find.text('5,200,470 MMK'), findsOneWidget);
    expect(find.textContaining('10 – 1,000 USD'), findsOneWidget);
    expect(find.text('Send to Escrow'), findsOneWidget);
  });
}
