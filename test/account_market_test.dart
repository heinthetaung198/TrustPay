import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/account_market_screen.dart';
import 'package:trustpay/screens/escrow_screen.dart';
import 'package:trustpay/screens/marketplace_screen.dart';
import 'package:trustpay/services/listings_store.dart';
import 'package:trustpay/services/account_listings_service.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/chat_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

/// Account marketplace (Gary 2026-12-17): hybrid buyer/seller
/// direct + verified sellers, direct publish, 1% fee, escrow
/// chat reuse. Goldens at 390px EN + Myanmar.

class _FakeAuth extends ChangeNotifier implements AuthService {
  _FakeAuth({this.signedIn = true});
  final bool signedIn;
  @override
  User? get currentUser => null;
  @override
  String? get uid => signedIn ? 'buyer-1' : null;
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

class _FakeAccountListings implements AccountListingsService {
  List<AccountListing> active = [];
  List<AccountListing> mine = [];
  AccountListing? created;
  String? deletedId;
  String? statusSet;
  Order? reservedOrder;
  (String, String, String)? reported;

  @override
  Stream<List<AccountListing>> watchActive(String category) => Stream.value(
      active.where((l) => l.category == category).toList());
  @override
  Stream<List<AccountListing>> watchMine(String uid) =>
      Stream.value(mine);
  @override
  Future<String> createListing(AccountListing listing) async {
    created = listing;
    return 'new-listing';
  }

  @override
  Future<void> setStatus(String listingId, String status) async {
    statusSet = '$listingId:$status';
  }

  @override
  Future<void> deleteListing(String listingId) async {
    deletedId = listingId;
  }

  @override
  Future<Order> reserveAndCreateOrder(Order order) async {
    reservedOrder = order;
    return order.copyWith(id: 'account-order-1');
  }

  @override
  Future<void> reportListing({
    required String listingId,
    required String reporterId,
    required String reason,
  }) async {
    reported = (listingId, reporterId, reason);
  }
}

class _FakeOrders implements OrdersService {
  @override
  Future<String> createOrder(Order order) async => 'order1';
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

AccountListing _listing({
  String id = 'acc1',
  String category = 'game',
  String sellerId = 'seller-1',
  bool verified = true,
  String status = 'active',
}) =>
    AccountListing(
      id: id,
      sellerId: sellerId,
      sellerName: 'Ko Zaw',
      sellerVerified: verified,
      category: category,
      platform:
          category == 'game' ? 'Mobile Legends' : 'YouTube',
      title: category == 'game'
          ? 'Mythic account, 120 skins'
          : 'Monetized channel, 85K subs',
      description: category == 'game'
          ? 'Mythic Glory, all heroes, clean bind email.'
          : 'YPP approved, monthly revenue, Myanmar audience.',
      priceMmk: 150000,
      status: status,
      createdAt: DateTime.utc(2026, 12, 17),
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

Widget _wrap(Widget child,
    {_FakeAuth? auth, _FakeAccountListings? listings}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(
          value: auth ?? _FakeAuth()),
      Provider<AccountListingsService>.value(
          value: listings ?? _FakeAccountListings()),
      Provider<OrdersService>.value(value: _FakeOrders()),
      Provider<ChatService>.value(value: ChatService()),
      ChangeNotifierProvider<ListingsStore>(
          create: (_) =>
              ListingsStore(listingsStream: Stream.value(const []))),
      ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
    ],
    child: MaterialApp(theme: TpTheme.light(), home: child),
  );
}

Future<void> _pump(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

AccountMarketScreen _market(L10n l10n,
        {void Function(Order)? onOpenEscrow}) =>
    AccountMarketScreen(
      l10n: l10n,
      myanmar: l10n.my,
      onLanguageChanged: (_) {},
      onOpenEscrow: onOpenEscrow ?? (_) {},
    );

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  test('account order math: price + 1% fee = total', () {
    final order = _listing().toOrder(buyerId: 'buyer-1');
    expect(order.isAccount, isTrue);
    expect(order.agentId, 'seller-1');
    expect(order.exchangeMmk, 150000);
    expect(order.feeMmk, 1500);
    expect(order.totalMmk, 151500);
    final map = order.toMap();
    expect(map['type'], 'account');
    expect(map['title'], 'Mythic account, 120 skins');
    expect(map['currency'], 'MMK');
    final back = Order.fromMap({
      ...map,
      'createdAt': DateTime.utc(2026, 12, 17),
      'updatedAt': DateTime.utc(2026, 12, 17),
    }, docId: 'o1');
    expect(back.isAccount, isTrue);
    expect(back.title, 'Mythic account, 120 skins');
    expect(back.totalMmk, 151500);
  });

  test('listing validation mirror', () {
    expect(
        FirestoreAccountListingsService.isValidListing(_listing()),
        isTrue);
    expect(
        FirestoreAccountListingsService.isValidListing(
            _listing().copyWith(status: 'active')),
        isTrue);
    final badPrice = AccountListing(
      id: 'x',
      sellerId: 's',
      sellerName: 'S',
      category: 'game',
      platform: 'ML',
      title: 'T',
      description: 'D',
      priceMmk: 0,
      createdAt: DateTime.utc(2026),
    );
    expect(FirestoreAccountListingsService.isValidListing(badPrice),
        isFalse);
  });

  testWidgets('market: game tab lists, verified badge, buy sheet',
      (tester) async {
    final listings = _FakeAccountListings()
      ..active = [_listing(), _listing(id: 'acc2', category: 'monetized')];
    Order? opened;
    await _pump(
        tester,
        _wrap(_market(const L10n(false), onOpenEscrow: (o) => opened = o),
            listings: listings));
    expect(find.text('Mythic account, 120 skins'), findsOneWidget);
    expect(find.byKey(const ValueKey('greenMark')), findsWidgets);
    expect(find.text('150,000 MMK'), findsOneWidget);
    expect(find.text('Monetized channel, 85K subs'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('accountBuy_acc1')));
    await tester.pumpAndSettle();
    expect(find.text('151,500 MMK'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('accountBuyConfirm')));
    await tester.pumpAndSettle();
    expect(opened, isNotNull);
    expect(opened!.isAccount, isTrue);
    expect(opened!.totalMmk, 151500);
    expect(tester.takeException(), isNull);
  });

  testWidgets('market golden EN 390', (tester) async {
    final listings = _FakeAccountListings()
      ..active = [
        _listing(),
        _listing(id: 'acc3', verified: false),
      ];
    await _pump(tester,
        _wrap(_market(const L10n(false)), listings: listings));
    await expectLater(find.byType(AccountMarketScreen),
        matchesGoldenFile('goldens/account_market_390.png'));
  });

  testWidgets('market golden Myanmar 390', (tester) async {
    final listings = _FakeAccountListings()
      ..active = [
        _listing(),
        _listing(id: 'acc3', verified: false),
      ];
    await _pump(tester,
        _wrap(_market(const L10n(true)), listings: listings));
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(AccountMarketScreen),
        matchesGoldenFile('goldens/account_market_my_390.png'));
  });

  testWidgets('sell form: validation visible, publish creates',
      (tester) async {
    final listings = _FakeAccountListings();
    await _pump(
        tester,
        _wrap(
            SellAccountScreen(
              l10n: const L10n(false),
              myanmar: false,
              onLanguageChanged: (_) {},
            ),
            listings: listings));
    await tester.tap(find.byKey(const ValueKey('publishAccountButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sellAccountError')),
        findsOneWidget);
    expect(listings.created, isNull);

    await tester.enterText(
        find.byKey(const ValueKey('sellPlatformField')), 'Mobile Legends');
    await tester.enterText(
        find.byKey(const ValueKey('sellTitleField')), 'Mythic account');
    await tester.enterText(
        find.byKey(const ValueKey('sellDescriptionField')),
        'All heroes, 120 skins.');
    await tester.enterText(
        find.byKey(const ValueKey('sellPriceField')), '150000');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('publishAccountButton')));
    await tester.pumpAndSettle();
    expect(listings.created, isNotNull);
    expect(listings.created!.priceMmk, 150000);
    expect(listings.created!.sellerVerified, isFalse);
  });

  testWidgets('sell form golden Myanmar 390', (tester) async {
    await _pump(
        tester,
        _wrap(SellAccountScreen(
          l10n: const L10n(true),
          myanmar: true,
          onLanguageChanged: (_) {},
        )));
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(SellAccountScreen),
        matchesGoldenFile('goldens/sell_account_my_390.png'));
  });

  testWidgets('sell form golden EN 390', (tester) async {
    await _pump(
        tester,
        _wrap(SellAccountScreen(
          l10n: const L10n(false),
          myanmar: false,
          onLanguageChanged: (_) {},
        )));
    await expectLater(find.byType(SellAccountScreen),
        matchesGoldenFile('goldens/sell_account_390.png'));
  });

  testWidgets('account escrow card + system lines, no rate',
      (tester) async {
    final order = _listing()
        .toOrder(buyerId: 'buyer-1')
        .copyWith(id: 'o1', status: 'pending_agent');
    await _pump(
        tester,
        _wrap(PushedEscrowScreen(
          l10n: const L10n(false),
          order: order,
          orderId: null,
          myanmar: false,
          onLanguageChanged: (_) {},
        )));
    expect(find.text('Mythic account, 120 skins'), findsWidgets);
    expect(find.text('150,000 MMK'), findsOneWidget);
    expect(find.text('1,500 MMK'), findsOneWidget);
    expect(find.text('151,500 MMK'), findsWidgets);
    // Checklist pinned above chat, visible before expanding.
    expect(find.byKey(const ValueKey('handoverChecklist')),
        findsOneWidget);
    expect(find.text('Handover checklist'), findsOneWidget);
    await tester.tap(find.text('Handover checklist'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Buyer checklist'), findsOneWidget);
    expect(find.textContaining('recovery phone'), findsOneWidget);
    expect(find.textContaining('Log out all other devices'),
        findsOneWidget);
    expect(find.textContaining('Owner/Admin role'), findsOneWidget);
    expect(find.textContaining('never give an OTP'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(PushedEscrowScreen),
        matchesGoldenFile('goldens/account_escrow_390.png'));
  });

  testWidgets('account escrow golden Myanmar 390', (tester) async {
    final order = _listing()
        .toOrder(buyerId: 'buyer-1')
        .copyWith(id: 'o1', status: 'pending_payment');
    await _pump(
        tester,
        _wrap(PushedEscrowScreen(
          l10n: const L10n(true),
          order: order,
          orderId: null,
          myanmar: true,
          onLanguageChanged: (_) {},
        )));
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(PushedEscrowScreen),
        matchesGoldenFile('goldens/account_escrow_my_390.png'));
  });

  testWidgets('own listing: no buy, mark sold + delete shown',
      (tester) async {
    final listings = _FakeAccountListings()
      ..active = [_listing(sellerId: 'buyer-1')];
    await _pump(tester,
        _wrap(_market(const L10n(false)), listings: listings));
    expect(find.byKey(const ValueKey('accountBuy_acc1')), findsNothing);
    expect(find.byKey(const ValueKey('accountMarkSold_acc1')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('accountDelete_acc1')),
        findsOneWidget);
  });

  testWidgets('reserved own listing: no mark-sold, no delete',
      (tester) async {
    // While reserved the escrow order owns the listing (rules
    // lock the seller out; notifyOrderStatus flips it).
    await _pump(
        tester,
        _wrap(AccountListingCard(
          l10n: const L10n(false),
          listing: _listing(sellerId: 'buyer-1', status: 'reserved'),
          isMine: true,
          canDelete: true,
          onBuy: () {},
          onDelete: () {},
          onMarkSold: () {},
        )));
    expect(find.byKey(const ValueKey('accountMarkSold_acc1')),
        findsNothing);
    expect(find.byKey(const ValueKey('accountDelete_acc1')),
        findsNothing);
    expect(find.byKey(const ValueKey('accountBuy_acc1')), findsNothing);
  });

  testWidgets('report listing: flag, reason dialog, write (M3)',
      (tester) async {
    final listings = _FakeAccountListings()..active = [_listing()];
    await _pump(tester,
        _wrap(_market(const L10n(false)), listings: listings));
    expect(find.byKey(const ValueKey('accountReport_acc1')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('accountReport_acc1')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('reportReasonField')), 'Scam price');
    await tester.tap(find.byKey(const ValueKey('reportConfirm')));
    await tester.pumpAndSettle();
    expect(listings.reported, ('acc1', 'buyer-1', 'Scam price'));
    expect(find.textContaining('Report sent'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('own listing: no report button', (tester) async {
    final listings = _FakeAccountListings()
      ..active = [_listing(sellerId: 'buyer-1')];
    await _pump(tester,
        _wrap(_market(const L10n(false)), listings: listings));
    expect(find.byKey(const ValueKey('accountReport_acc1')),
        findsNothing);
  });

  testWidgets('signed out: sell gate message', (tester) async {
    await _pump(
        tester,
        _wrap(_market(const L10n(false)),
            auth: _FakeAuth(signedIn: false)));
    await tester.tap(find.byKey(const ValueKey('sellAccountButton')));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to sell an account'), findsOneWidget);
  });

  testWidgets('marketplace 3 sub-tabs: money / monetization / game',
      (tester) async {
    final listings = _FakeAccountListings()
      ..active = [_listing(), _listing(id: 'acc2', category: 'monetized')];
    var section = 'money';
    await _pump(
        tester,
        _wrap(
            StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: MarketplaceScreen(
                  l10n: const L10n(false),
                  myanmar: false,
                  onLanguageChanged: (_) {},
                  onOpenEscrow: (_) {},
                  section: section,
                  onSectionChanged: (s) => setState(() => section = s),
                ),
              ),
            ),
            listings: listings));
    expect(find.byKey(const ValueKey('marketplaceSectionTabs')),
        findsOneWidget);
    expect(find.text('Money Transfer'), findsOneWidget);
    expect(find.text('Monetization'), findsOneWidget);
    expect(find.text('Game Accounts'), findsOneWidget);
    // Money sub-tab: currency marketplace, no account listings.
    expect(find.text('Mythic account, 120 skins'), findsNothing);
    await expectLater(find.byType(MarketplaceScreen),
        matchesGoldenFile('goldens/marketplace_tabs_390.png'));

    await tester.tap(find.text('Monetization'));
    await tester.pumpAndSettle();
    expect(section, 'monetized');
    expect(find.text('Monetized channel, 85K subs'), findsOneWidget);
    expect(find.byKey(const ValueKey('sellAccountButton')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('myAccountListingsChip')),
        findsOneWidget);

    await tester.tap(find.text('Game Accounts'));
    await tester.pumpAndSettle();
    expect(section, 'game');
    expect(find.text('Mythic account, 120 skins'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('marketplace tabs golden Myanmar 390', (tester) async {
    final listings = _FakeAccountListings()..active = [_listing()];
    await _pump(
        tester,
        _wrap(
            Scaffold(
              body: MarketplaceScreen(
                l10n: const L10n(true),
                myanmar: true,
                onLanguageChanged: (_) {},
                onOpenEscrow: (_) {},
                section: 'game',
                onSectionChanged: (_) {},
              ),
            ),
            listings: listings));
    expect(find.text('ငွေလွှဲ'), findsOneWidget);
    expect(find.text('Monetization'), findsOneWidget);
    expect(find.text('ဂိမ်း အကောင့်'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(MarketplaceScreen),
        matchesGoldenFile('goldens/marketplace_tabs_my_390.png'));
  });
}
