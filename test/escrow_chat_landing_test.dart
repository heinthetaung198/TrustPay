import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/main.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/escrow_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/chat_service.dart';
import 'package:trustpay/services/listings_store.dart';
import 'package:trustpay/services/orders_service.dart';

/// Regression tests for Gary's reports (2026-12-09):
///  (a) after confirming an order on the Marketplace, the app must
///      land the user directly IN the escrow chat — the chat
///      messages AND the message input immediately visible without
///      scrolling, at 390px phone width — and the escrow card's
///      numbers are locked to the order's fixed values (no editable
///      amount field).
///  (b) the EscrowScreen is a Column, not one long ListView: the
///      escrow card sits fixed on top, the chat below it, and the
///      messages area is a bounded scroll region with the input
///      pinned at the bottom — many messages must scroll inside
///      that area while the card and the input stay put, and the
///      page must not grow taller. The step-by-step timeline is
///      gone (Gary had it removed).
///
/// Landing causes fixed earlier (the fresh landing already showed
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
  int _next = 0;

  @override
  Future<String> createOrder(Order order) async => 'order${++_next}';

  @override
  Stream<List<Order>> watchOrdersForBuyer(String uid) =>
      Stream.value(const []);

  @override
  Stream<List<Order>> watchOrdersForAgent(String uid) =>
      Stream.value(const []);

  @override
  Stream<List<Order>> watchAllOrders() => Stream.value(const []);
  @override
  Stream<Order?> watchOrder(String orderId) => Stream.value(null);

  @override
  Future<void> updateOrderStatus(String orderId, String status, {String? cancelReason}) async {
    if (status == 'paid') paidIds.add(orderId);
  }
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => 'sent';
}

/// Signed-in fake auth: the Marketplace order gate requires
/// sign-in, so landing tests run as a signed-in buyer.
class _FakeAuthService extends ChangeNotifier implements AuthService {
  @override
  User? get currentUser => null; // firebase_auth User has no ctor.
  @override
  String? get uid => 'test-buyer';
  @override
  Stream<User?> get authStateChanges => Stream.value(null);
  @override
  Future<void> signInWithGoogle() async {}
  @override
  Future<void> signOut() async {}
  @override
  bool get isSignedIn => true;
  @override
  bool get isAdmin => false;
  @override
  Stream<String> get roleStream => Stream.value('user');
  @override
  String get currentRole => 'user';
  @override
  bool get currentVerified => false;
  @override
  String? get currentDisplayName => null;
  @override
  String? get currentIntent => 'user';
  @override
  bool get intentLoaded => true;
  @override
  Future<void> saveIntent(String intent) async {}
}

/// Stateful chat fake: sent messages appear in the stream, like
/// Firestore. Fixed time keeps goldens deterministic.
class _StatefulChatService extends ChatService {
  final _messages = <String, List<ChatMessage>>{};
  final _controllers = <String, StreamController<List<ChatMessage>>>{};

  StreamController<List<ChatMessage>> _controller(String orderId) =>
      _controllers.putIfAbsent(
          orderId, () => StreamController<List<ChatMessage>>.broadcast());

  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) async* {
    yield List.of(_messages[orderId] ?? const []);
    yield* _controller(orderId).stream;
  }

  @override
  Future<void> sendMessage(String orderId,
      {required String senderId,
      required String senderRole,
      required String senderName,
      required String text}) async {
    final list = _messages.putIfAbsent(orderId, () => []);
    list.add(ChatMessage(text, false, '10:03',
        senderId: senderId, senderRole: senderRole, senderName: senderName));
    _controller(orderId).add(List.of(list));
  }
}

/// Chat history with FIXED timestamps: user-sent messages carry
/// the real wall-clock time, which makes any golden containing
/// them flaky across minutes — these 25 agent messages all read
/// '10:03', so the many-messages goldens are deterministic.
class _FixedChatService extends ChatService {
  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) =>
      Stream.value([
        for (var i = 0; i < 25; i++)
          ChatMessage('message $i', false, '10:03',
              senderId: 'test-agent',
              senderRole: 'agent',
              senderName: 'Test Agent'),
      ]);

  @override
  Future<void> sendMessage(String orderId,
      {required String senderId,
      required String senderRole,
      required String senderName,
      required String text}) async {}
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
    await tester.pumpWidget(TrustPayApp(
      initialMyanmar: myanmar,
      authService: _FakeAuthService(),
      ordersService: _FakeOrdersService(),
      chatService: _StatefulChatService(),
    ));
    await tester.pumpAndSettle();
  }

  /// Pump an EscrowScreen directly (local-only chat, no order id):
  /// fast and deterministic for message-list behaviour.
  Widget wrapEscrow(EscrowScreen screen,
          {bool myanmar = false, ChatService? chat}) =>
      MultiProvider(
        providers: [
          ChangeNotifierProvider<RatesStore>(
              create: (_) => RatesStore()),
          Provider<OrdersService>.value(value: _FakeOrdersService()),
          if (chat != null) Provider<ChatService>.value(value: chat),
        ],
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
                body: screen)),
      );

  Order testOrder({String direction = 'buy', double amount = 10}) {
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
    return Order(
        listing: listing,
        direction: direction,
        amount: amount,
        payMmk: 54126);
  }

  Future<void> pumpEscrowDirect(WidgetTester tester,
      {bool myanmar = false, Order? order}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(wrapEscrow(
        EscrowScreen(
            l10n: L10n(myanmar), order: order ?? testOrder()),
        myanmar: myanmar));
    await tester.pumpAndSettle();
  }

  /// Pump an EscrowScreen with 25 pre-loaded agent messages at
  /// fixed times (see _FixedChatService): deterministic layout
  /// for the many-messages scroll tests and goldens.
  Future<void> pumpEscrowWithFixedMessages(WidgetTester tester,
      {bool myanmar = false}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(wrapEscrow(
        EscrowScreen(
            l10n: L10n(myanmar),
            order: testOrder(),
            orderId: 'order1'),
        myanmar: myanmar,
        chat: _FixedChatService()));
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

  /// Send [n] messages through the chat input (local-only chat,
  /// so each send is a synchronous setState).
  Future<void> sendMessages(WidgetTester tester, int n, String hint) async {
    final input = find.widgetWithText(TextField, hint);
    for (var i = 0; i < n; i++) {
      await tester.enterText(input, 'message $i');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
    }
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

  /// The messages ListView inside the EscrowScreen (the only
  /// scrollable part of the screen).
  Finder messagesList() => find.descendant(
      of: find.byType(EscrowScreen), matching: find.byType(ListView));

  /// The Scrollable of the messages list (for scroll positions
  /// and scrollUntilVisible).
  Finder messagesScrollable() => find.descendant(
      of: messagesList(), matching: find.byType(Scrollable));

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

    expect(find.text('ချက်နှင့် Escrow (ကြားခံငွေထိန်းသိမ်းမှု)'), findsOneWidget);
    expect(find.textContaining('အော်ဒါအကျဉ်းချုပ်'), findsOneWidget);
    expectInputOnScreen(tester, 'စာရိုက်ပါ…');
  });

  testWidgets(
      'second order lands with chat visible even after scrolling messages',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester, marketplaceLabel: 'Marketplace');
    await confirmBuy(tester);
    expectInputOnScreen(tester, 'Type a message…');

    // Fill the messages area so it scrolls, then scroll it:
    // the card above and the input below must stay put.
    await sendMessages(tester, 15, 'Type a message…');
    final cardBefore = tester.getRect(find.text('Escrow Order'));
    final inputBefore =
        tester.getRect(find.widgetWithText(TextField, 'Type a message…'));
    await tester.drag(messagesList(), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Escrow Order')), cardBefore);
    expect(
        tester.getRect(find.widgetWithText(TextField, 'Type a message…')),
        inputBefore);

    // Back out of the pushed chat (lands on the Orders list),
    // then Marketplace, and place ANOTHER order with identical
    // content: the landing must still show the chat (fresh
    // screen — the previous order's messages are gone) with
    // the input on screen.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    await confirmBuy(tester);

    expect(find.text('message 0'), findsNothing);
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

  testWidgets('order id arriving later does not reset the chat',
      (tester) async {
    final order = testOrder();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(wrapEscrow(
        EscrowScreen(l10n: const L10n(false), order: order)));
    await tester.pumpAndSettle();

    // Type a message while still local-only (no id yet).
    await tester.enterText(
        find.widgetWithText(TextField, 'Type a message…'), 'hello agent');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('hello agent'), findsOneWidget);

    // The background persist finishes: same order, now with an id.
    await tester.pumpWidget(wrapEscrow(EscrowScreen(
        l10n: const L10n(false), order: order, orderId: 'order1')));
    await tester.pumpAndSettle();

    // Nothing reset: the typed message survives the id arriving.
    expect(find.text('hello agent'), findsOneWidget);
  });

  testWidgets('escrow card (Buy) locks the amount: read-only fixed numbers',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester, marketplaceLabel: 'Marketplace');
    await confirmBuy(tester);

    // The escrow card sits fixed on top and the only TextField
    // on the screen is the chat input — no editable amount
    // field anywhere.
    expect(find.byKey(const ValueKey('escrowAmountField')), findsNothing);
    expect(find.byType(TextField), findsOneWidget);

    // Fixed numbers: pay 54,126 (amount row + total row),
    // fee 536, receive 10 USD. No Pay button and no min/max
    // range hint anywhere on the card (Gary had both removed).
    expect(find.text('54,126 MMK'), findsWidgets);
    expect(find.text('536 MMK'), findsOneWidget);
    expect(find.text('10 USD'), findsOneWidget);
    expect(find.text('Pay to Escrow'), findsNothing);
    expect(find.textContaining('Min 54,126 MMK'), findsNothing);

    // No timeline anywhere on the screen (Gary had it removed).
    expect(find.text('Order created'), findsNothing);
    expect(find.text('Completed'), findsNothing);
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
    // MMK received. (The gross exchange value is not a row on
    // the Sell card — only the net total.) No Send button and
    // no min/max range hint anywhere on the card (Gary had
    // both removed).
    expect(find.text('1,000 USD'), findsOneWidget);
    expect(find.text('52,530 MMK'), findsOneWidget);
    expect(find.text('5,200,470 MMK'), findsOneWidget);
    expect(find.text('Send to Escrow'), findsNothing);
    expect(find.textContaining('10 – 1,000 USD'), findsNothing);

    // No timeline anywhere on the screen.
    expect(find.text('Order created'), findsNothing);
    expect(find.text('Completed'), findsNothing);
  });

  testWidgets('reordered screen: escrow card on top, chat below (golden)',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester, marketplaceLabel: 'Marketplace');
    await confirmBuy(tester);

    // Card on top, chat below it, input pinned at the bottom —
    // no scrolling needed to see the whole order.
    final cardRect = tester.getRect(find.text('Escrow Order'));
    final chatRect = tester.getRect(find.text('Chat & Escrow'));
    final inputRect =
        tester.getRect(find.widgetWithText(TextField, 'Type a message…'));
    expect(cardRect.top, lessThan(chatRect.top),
        reason: 'escrow card must sit above the chat, not below it');
    expect(inputRect.bottom, lessThanOrEqualTo(844));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escrow_reordered_390.png'),
    );
  });

  testWidgets(
      'reordered screen: escrow card on top, chat below, Myanmar (golden)',
      (tester) async {
    await pumpApp(tester, myanmar: true);
    await seedTestListing(tester, marketplaceLabel: 'ဈေးကွက်');
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ဝယ် USD'));
    await tester.pumpAndSettle();

    final cardRect = tester.getRect(find.text('Escrow (ကြားခံငွေထိန်းသိမ်းမှု) အော်ဒါ'));
    final chatRect = tester.getRect(find.text('ချက်နှင့် Escrow (ကြားခံငွေထိန်းသိမ်းမှု)'));
    final inputRect =
        tester.getRect(find.widgetWithText(TextField, 'စာရိုက်ပါ…'));
    expect(cardRect.top, lessThan(chatRect.top),
        reason: 'escrow card must sit above the chat, not below it');
    expect(inputRect.bottom, lessThanOrEqualTo(844));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escrow_reordered_my_390.png'),
    );
  });

  testWidgets(
      'many messages scroll inside the messages area; card and input stay put',
      (tester) async {
    // Messages are pre-loaded at fixed times (see
    // _FixedChatService): the golden is deterministic.
    await pumpEscrowWithFixedMessages(tester);

    // The messages list is scrollable now: its content exceeds
    // the bounded area. The card is on top and the input is
    // pinned at the bottom.
    final listState =
        tester.state<ScrollableState>(messagesScrollable());
    expect(listState.position.maxScrollExtent, greaterThan(0));

    // Auto-scroll put the latest message at the bottom, so the
    // oldest (the order summary) is scrolled out of the list.
    expect(find.textContaining('Order summary'), findsNothing);
    final cardBefore = tester.getRect(find.text('Escrow Order'));
    final inputBefore =
        tester.getRect(find.widgetWithText(TextField, 'Type a message…'));

    // Scroll the messages area back up to the oldest message:
    // the card and the input must not move a pixel.
    // Negative delta: scroll toward the start (oldest message).
    await tester.scrollUntilVisible(
      find.textContaining('Order summary'),
      -300,
      scrollable: messagesScrollable(),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Escrow Order')), cardBefore);
    expect(
        tester.getRect(find.widgetWithText(TextField, 'Type a message…')),
        inputBefore);
    expect(find.textContaining('Order summary'), findsOneWidget);

    // Back to the bottom: latest message visible above the input.
    await tester.scrollUntilVisible(
      find.text('message 24'),
      300,
      scrollable: messagesScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('message 24'), findsOneWidget);
    expectInputOnScreen(tester, 'Type a message…');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escrow_chat_many_messages_390.png'),
    );
  });

  testWidgets(
      'many messages scroll inside the messages area; card and input stay put, Myanmar',
      (tester) async {
    await pumpEscrowWithFixedMessages(tester, myanmar: true);

    final listState =
        tester.state<ScrollableState>(messagesScrollable());
    expect(listState.position.maxScrollExtent, greaterThan(0));
    expect(find.textContaining('အော်ဒါအကျဉ်းချုပ်'), findsNothing);
    final cardBefore = tester.getRect(find.text('Escrow (ကြားခံငွေထိန်းသိမ်းမှု) အော်ဒါ'));
    final inputBefore =
        tester.getRect(find.widgetWithText(TextField, 'စာရိုက်ပါ…'));

    // Negative delta: scroll toward the start (oldest message).
    await tester.scrollUntilVisible(
      find.textContaining('အော်ဒါအကျဉ်းချုပ်'),
      -300,
      scrollable: messagesScrollable(),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Escrow (ကြားခံငွေထိန်းသိမ်းမှု) အော်ဒါ')), cardBefore);
    expect(
        tester.getRect(find.widgetWithText(TextField, 'စာရိုက်ပါ…')),
        inputBefore);
    expect(find.textContaining('အော်ဒါအကျဉ်းချုပ်'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('message 24'),
      300,
      scrollable: messagesScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('message 24'), findsOneWidget);
    expectInputOnScreen(tester, 'စာရိုက်ပါ…');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escrow_chat_many_messages_my_390.png'),
    );
  });
}
