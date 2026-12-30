import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/language_storage.dart';
import 'package:trustpay/listings_store.dart';
import 'package:trustpay/main.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/chat_service.dart';
import 'package:trustpay/services/orders_service.dart';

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

/// In-memory language storage for tests: stands in for the
/// browser's localStorage so the save/restore round-trip can be
/// tested without a browser.
class _FakeLanguageStorage implements LanguageStorage {
  bool? stored;

  @override
  bool? loadMyanmar() => stored;

  @override
  void saveMyanmar(bool myanmar) {
    stored = myanmar;
  }
}


/// Signed-in fake auth: the Marketplace order gate requires
/// sign-in, so order-flow tests run as a signed-in buyer.
class _FakeAuthService extends ChangeNotifier implements AuthService {
  _FakeAuthService({this.signedIn = true});
  final bool signedIn;
  @override
  User? get currentUser => null; // firebase_auth User has no ctor.
  @override
  String? get uid => signedIn ? 'test-buyer' : null;
  @override
  Stream<User?> get authStateChanges => Stream.value(null);
  @override
  Future<void> signInWithGoogle() async {}
  @override
  Future<void> signOut() async {}
  @override
  bool get isSignedIn => signedIn;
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

/// Orders fake: create succeeds with a fresh id per order, so
/// the optimistic landing attaches an id and the chat is the
/// shared (fake) remote chat, exactly like a signed-in buyer.
class _FakeOrdersService implements OrdersService {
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
  Future<void> updateOrderStatus(String orderId, String status, {String? cancelReason}) async {}
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => 'sent';
}

/// Stateful chat fake: sent messages appear in the stream, like
/// Firestore. Fixed time keeps goldens deterministic.
class _FakeChatService extends ChatService {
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

void main() {
  // Fonts for the golden test: loaded ONCE in setUpAll, NOT inside a
  // testWidgets body — awaiting FontLoader.load() inside testWidgets
  // hangs forever in the flutter_tester on this VM (verified
  // 2026-12-06: plain test + setUpAll load fine in seconds, the
  // same load inside testWidgets never returns).
  setUpAll(() async {
    await _loadGoldenFonts();
  });

  Future<void> pumpApp(WidgetTester tester,
      {bool signedIn = true}) async {
    // Tall viewport so the lazy ListViews build all children at once.
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(TrustPayApp(
      authService: _FakeAuthService(signedIn: signedIn),
      ordersService: _FakeOrdersService(),
      chatService: _FakeChatService(),
    ));
    await tester.pumpAndSettle();
  }

  /// Seeds one USD agent listing with the agent's OWN prices
  /// (default sell 5,359 / buy 5,253, 10–1,000) directly into the
  /// ListingsStore, and lands back on the Marketplace. The public
  /// post form is gone — only approved agents post, from their
  /// dashboard — so tests seed the store instead of filling a
  /// form. In tests Firebase is degraded, so addListing inserts
  /// locally (optimistic) and the listing appears immediately.
  /// The listing's prices are the agent's own and ignore the
  /// reference (in tests the live rate fetch fails, so the demo
  /// rates apply: USD display buy ref 4,469, sell ref 4,477).
  Future<void> seedTestListing(WidgetTester tester,
      {String sell = '5359', String buy = '5253'}) async {
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    final store = Provider.of<ListingsStore>(
        tester.element(find.byType(MaterialApp)),
        listen: false);
    await store.addListing(Listing(
      id: 'test-listing-usd',
      agentId: 'test-agent',
      agentName: 'Test Agent',
      currency: 'USD',
      sellPrice: double.parse(sell),
      buyPrice: double.parse(buy),
      minAmount: 10,
      maxAmount: 1000,
      createdAt: DateTime.now(),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'App loads with no demo data: Binance-style Marketplace, empty state',
      (tester) async {
    await pumpApp(tester, signedIn: false);

    // Brand + home content.
    expect(find.text('TrustPay'), findsWidgets);
    // Merchant hero replaces the Ads placeholder (Gary 2026-12-30).
    expect(find.text('Become a merchant, earn income'), findsOneWidget);
    expect(find.text('Advertise your business here'), findsNothing);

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

    // Bottom nav labels (scoped to the nav bar: the Profile tab
    // itself also shows a 'Profile' section title). Four tabs —
    // the Agent tab is gone (2026-12-07); agent actions live in
    // Profile.
    for (final label in ['Home', 'Marketplace', 'Orders', 'Profile']) {
      expect(
          find.descendant(
              of: find.byType(BottomNavigationBar),
              matching: find.text(label)),
          findsOneWidget);
    }

    // Marketplace: currency selector + Buy/Sell toggle + empty state.
    await tester.tap(find.text('Marketplace'));
    await tester.pumpAndSettle();
    // Signed out: the top button is Sign in (the public post
    // button is gone — only approved agents post, from their
    // dashboard).
    expect(find.byKey(const ValueKey('marketplaceSignInButton')),
        findsOneWidget);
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

    // Orders tab signed out shows the sign-in prompt (the tab is
    // the role-scoped order list now, not a single escrow screen).
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ordersSignInPrompt')),
        findsOneWidget);

    // Clean Profile: no history mixed in; Finance tab asks
    // signed-out users to sign in.
    await tester.tap(find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('Profile')));
    await tester.pumpAndSettle();
    expect(find.text('No orders yet'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('financeSubTab')));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to see your finance dashboard.'),
        findsOneWidget);
  });

  testWidgets(
      'Agent listing shows in the USD list, both ways',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester);

    // The seeded listing is visible in the USD list.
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
    await seedTestListing(tester);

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
    await seedTestListing(tester, sell: '5348', buy: '5231');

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
    await seedTestListing(tester, sell: '5348', buy: '5231');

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
      'Sell amount outside the range shows an error and disables confirm',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester);

    // Switch to the Sell tab and open the card.
    await tester.tap(find.text('Sell'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();

    // Above the maximum (1,000 USD): the error shows, the
    // summary uses the TYPED amount (not the clamped 1,000),
    // and confirm is disabled.
    await tester.enterText(
        find.byKey(const ValueKey('orderAmountField')), '100000');
    await tester.pumpAndSettle();
    expect(find.textContaining('between 10 and 1,000 USD'),
        findsOneWidget);
    // 100,000 USD x 5,253 = 525,300,000 exchanged — the summary
    // must NOT quietly compute the clamped 1,000 (5,253,000).
    expect(find.text('525,300,000 MMK'), findsOneWidget);
    expect(
        tester
            .widget<ElevatedButton>(
                find.byKey(const ValueKey('orderConfirmButton')))
            .onPressed,
        isNull);

    // Below the minimum (10 USD): same error, confirm disabled.
    await tester.enterText(
        find.byKey(const ValueKey('orderAmountField')), '1');
    await tester.pumpAndSettle();
    expect(find.textContaining('between 10 and 1,000 USD'),
        findsOneWidget);
    expect(
        tester
            .widget<ElevatedButton>(
                find.byKey(const ValueKey('orderConfirmButton')))
            .onPressed,
        isNull);

    // Back inside the range: the error clears and confirm works.
    await tester.enterText(
        find.byKey(const ValueKey('orderAmountField')), '100');
    await tester.pumpAndSettle();
    expect(find.textContaining('between 10 and 1,000 USD'), findsNothing);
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
    await seedTestListing(tester);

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
      'Confirm Buy opens the chat with Admin and the noti button works',
      (tester) async {
    await pumpApp(tester);
    await seedTestListing(tester);

    await tester.tap(find.text('Test Agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy USD'));
    await tester.pumpAndSettle();

    // Chat opens on the Orders tab with all three participants.
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Test Agent'), findsWidgets);
    expect(find.text('Admin'), findsWidgets);
    expect(find.text('Admin Gary'), findsNothing);
    // Agent-confirm step: buyer waits, must not pay yet.
    expect(find.textContaining('Do NOT pay yet'), findsOneWidget);
    expect(find.textContaining('Order summary: Buy 10 USD'), findsOneWidget);
    expect(find.text('54,126 MMK'), findsWidgets);

    // Chat starts empty apart from the summary + admin lines.
    expect(find.text('Hello! I want to buy USD 100.'), findsNothing);

    // Noti button: tap -> confirmation + system message in chat.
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

    // Demo display in tests (spread calibration, all currencies):
    // USD 4,469/4,477, THB ฿750/฿773, KRW 3.378/3.431,
    // MYR 1,064.3/1,081.0, SGD 3,439.4/3,493.2.
    // Every row shows MMK (THB quotes in baht, MMK in its label).
    expect(find.text('4,469 MMK'), findsOneWidget);
    expect(find.text('4,477 MMK'), findsOneWidget);
    expect(find.text('฿750'), findsOneWidget);
    expect(find.text('฿773'), findsOneWidget);
    expect(find.text('100,000 MMK ='), findsOneWidget);
    expect(find.text('3.378 MMK'), findsOneWidget);
    expect(find.text('3.431 MMK'), findsOneWidget);
    expect(find.text('1,064.3 MMK'), findsOneWidget);
    expect(find.text('1,081.0 MMK'), findsOneWidget);
    expect(find.text('3,439.4 MMK'), findsOneWidget);
    expect(find.text('3,493.2 MMK'), findsOneWidget);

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
    expect(find.text('4,469 MMK'), findsOneWidget);
    expect(find.text('4,477 MMK'), findsOneWidget);
    expect(find.text('฿750'), findsOneWidget);
    expect(find.text('฿773'), findsOneWidget);
    expect(find.text('1,064.3 MMK'), findsOneWidget);
    expect(find.text('3,439.4 MMK'), findsOneWidget);
  });

  /// Switches the app to Myanmar via the AppBar language toggle.
  Future<void> switchToMyanmar(WidgetTester tester) async {
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text('ငွေလဲနှုန်း'), findsOneWidget);
  }

  /// Seeds one THB agent listing (sell 640 / buy 630 baht per
  /// 100,000 MMK, 10–1,000) directly into the ListingsStore while
  /// the app is in Myanmar (same seeding approach as
  /// [seedTestListing] — the public post form is gone).
  Future<void> seedThbListingMyanmar(WidgetTester tester) async {
    await tester.tap(find.text('ဈေးကွက်'));
    await tester.pumpAndSettle();
    final store = Provider.of<ListingsStore>(
        tester.element(find.byType(MaterialApp)),
        listen: false);
    await store.addListing(Listing(
      id: 'test-listing-thb',
      agentId: 'test-agent',
      agentName: 'Test Agent',
      currency: 'THB',
      sellPrice: 640,
      buyPrice: 630,
      minAmount: 10,
      maxAmount: 1000,
      createdAt: DateTime.now(),
    ));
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
    expect(find.text('4,469 MMK'), findsOneWidget);
    expect(find.text('4,477 MMK'), findsOneWidget);
    expect(find.text('฿750'), findsOneWidget);
    expect(find.text('฿773'), findsOneWidget);
    // The Home CTA (Gary 2026-12-29) pushes categories below
    // the fold; scroll to them for the label regression check,
    // then back to the top for the golden.
    await tester.scrollUntilVisible(
      find.text('Monetized အကောင့်'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    // The Monetized tile label fits on one line now (the old
    // "Monetized အကောင့်များ" split the Myanmar word in two).
    expect(find.text('Monetized အကောင့်'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, 600));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home_my_390.png'),
    );
  });

  testWidgets(
      'Myanmar Marketplace at 390px: sign-in button glyphs in full (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);

    await tester.tap(find.text('ဈေးကွက်'));
    await tester.pumpAndSettle();

    // No layout overflow, and the top action is the Google sign-in
    // button (the public post button is gone) with its label
    // present in full.
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('marketplaceSignInButton')),
        findsOneWidget);
    expect(find.text('Google ဖြင့် ဝင်ရောက်ရန်'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/marketplace_my_390.png'),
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
    await seedThbListingMyanmar(tester);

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
    // Signed in: the order gate blocks signed-out taps.
    await tester.pumpWidget(TrustPayApp(
      authService: _FakeAuthService(),
      ordersService: _FakeOrdersService(),
      chatService: _FakeChatService(),
    ));
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);
    await seedThbListingMyanmar(tester);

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
    await seedThbListingMyanmar(tester);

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
    // Signed in: the order gate blocks signed-out taps.
    await tester.pumpWidget(TrustPayApp(
      authService: _FakeAuthService(),
      ordersService: _FakeOrdersService(),
      chatService: _FakeChatService(),
    ));
    await tester.pumpAndSettle();
    await switchToMyanmar(tester);
    await seedThbListingMyanmar(tester);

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

  testWidgets('Language choice is saved and restored across a restart',
      (tester) async {
    final storage = _FakeLanguageStorage();
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // Start in English, switch to Myanmar with the header toggle.
    await tester.pumpWidget(TrustPayApp(languageStorage: storage));
    await tester.pumpAndSettle();
    expect(find.text('EN'), findsOneWidget);
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text('မြန်မာ'), findsOneWidget);
    expect(find.text('ပင်မ'), findsOneWidget);
    expect(storage.stored, isTrue);

    // Simulated restart: a fresh app reading the same storage
    // restores Myanmar instead of resetting to English.
    await tester.pumpWidget(TrustPayApp(
      initialMyanmar: storage.loadMyanmar() ?? false,
      languageStorage: storage,
    ));
    await tester.pumpAndSettle();
    expect(find.text('မြန်မာ'), findsOneWidget);
    expect(find.text('ပင်မ'), findsOneWidget);

    // Switch back to English: the stored choice follows.
    await tester.tap(find.text('မြန်မာ'));
    await tester.pumpAndSettle();
    expect(find.text('EN'), findsOneWidget);
    expect(storage.stored, isFalse);
  });

  test('Language storage starts with nothing stored', () {
    final storage = createLanguageStorage();
    expect(storage.loadMyanmar(), isNull);
  });
}
