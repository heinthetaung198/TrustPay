// Re-audit 2026-12-20 client residuals: lookalike names +
// email-as-name, account reserve via HTTPS function, TTL
// stamps, dispute freeze + admin resolve matrix/golden.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/language_scope.dart';
import 'package:trustpay/name_screening.dart';
import 'package:trustpay/rates.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/account_market_screen.dart';
import 'package:trustpay/screens/escrow_screen.dart';
import 'package:trustpay/services/account_listings_service.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/services/ttl.dart';
import 'package:trustpay/widgets.dart';

import 'agent_ui_test.dart' show FakeAuthService, FakeOrdersService;

class _RecordingOrders extends FakeOrdersService {
  final List<(String, String)> updates = [];
  @override
  Future<void> updateOrderStatus(String orderId, String status,
      {String? cancelReason}) async {
    updates.add((orderId, status));
  }
}

Order _order(String status, {String type = 'money'}) => Order(
      listing: Listing(
        id: 'l1',
        agentId: 'agent1',
        agentName: 'Test Agent',
        currency: 'THB',
        sellPrice: 620,
        buyPrice: 650,
        minAmount: 100,
        maxAmount: 100000,
        createdAt: DateTime(2026, 12, 19),
      ),
      direction: 'buy',
      amount: 620,
      payMmk: 101000,
      id: 'order1',
      buyerId: 'buyer1',
      agentId: 'agent1',
      status: status,
      createdAt: DateTime.now(),
      type: type,
      title: type == 'account' ? 'MLBB account' : '',
      category: type == 'account' ? 'game' : '',
      platform: type == 'account' ? 'Mobile Legends' : '',
    );

Order _accountOrder() => AccountListing(
      id: 'acc1',
      sellerId: 'seller1',
      sellerName: 'Ko Zaw',
      category: 'game',
      platform: 'Mobile Legends',
      title: 'Mythic account',
      description: 'Clean bind.',
      priceMmk: 150000,
      createdAt: DateTime.utc(2026, 12, 20),
    ).toOrder(buyerId: 'buyer1');

Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final bytes = await File(path).readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  const m = '/home/hatch/flutter/bin/cache/artifacts/material_fonts';
  await load('Roboto', '$m/Roboto-Regular.ttf');
  await load('Roboto', '$m/Roboto-Bold.ttf');
  await load('Noto Sans Myanmar',
      '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Regular.ttf');
  await load('Noto Sans Myanmar',
      '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Bold.ttf');
  await load('MaterialIcons', '$m/MaterialIcons-Regular.otf');
}

void main() {
  setUpAll(_loadFonts);

  group('lookalike / confusable names', () {
    test('homoglyph, leet, separator and fullwidth variants', () {
      for (final name in [
        'Аdmin', // Cyrillic А
        'Admіn', // Ukrainian і
        'ΤrustPay', // Greek Τ
        'Trust-Pay',
        'trust_pay',
        'T r u s t P a y',
        '4dm1n',
        '7ru57p4y',
        'Trus+Pay',
        r'$upport',
        '0fficial',
        'Escrow​Team', // zero-width
        'Ádmin', // combining/precomposed accent
        'Ａｄｍｉｎ', // fullwidth
        'Gаry', // Cyrillic а in Gary
        'Gary',
        'KPay Official',
        'အက်မင်',
      ]) {
        expect(isReservedDisplayName(name), isTrue, reason: name);
      }
    });

    test('email-shaped names are never public names', () {
      for (final name in [
        'ko@example.com',
        'admin.gary@gmail.com',
        'ko @ example.com',
      ]) {
        expect(isEmailLikeName(name), isTrue, reason: name);
        expect(isReservedDisplayName(name), isTrue, reason: name);
        expect(safeDisplayName(name, fallback: 'Seller'), 'Seller');
      }
      expect(isEmailLikeName('Ko Zaw'), isFalse);
    });

    test('re-audit2 exotic lookalike names are reserved', () {
      for (final name in [
        'Ⓐⓓⓜⓘⓝ', // circled
        '⒜⒟⒨⒤⒩', // parenthesized
        'ᴀᴅᴍɪɴ', // small caps
        '𝗔𝗱𝗺𝗶𝗻', // math sans bold
        '𝒜𝒹𝓂𝒾𝓃', // math script
        '𝔄𝔡𝔪𝔦𝔫', // math fraktur
        '𝐓𝐫𝐮𝐬𝐭𝐏𝐚𝐲', // math bold
        'օfficial', // Armenian oh
        'ᵃᵈᵐⁱⁿ', // modifier letters
        'ₐdₘᵢₙ', // subscripts
        'Admin\u202E Gary', // bidi override
      ]) {
        expect(isReservedDisplayName(name), isTrue, reason: name);
      }
      expect(normalizeDisplayName('Ⓐⓓⓜⓘⓝ'), 'admin');
      expect(normalizeDisplayName('ᴀᴅᴍɪɴ'), 'admin');
      expect(isReservedDisplayName('Ko Zaw'), isFalse);
    });

    test('re-audit2 listing text impersonation screening', () {
      expect(isImpersonatingListingTitle('Admin Gary — KPay လွှဲ'),
          isTrue);
      expect(isImpersonatingListingTitle('TrustPay official'), isTrue);
      expect(isImpersonatingListingTitle('Ⓐⓓⓜⓘⓝ account'), isTrue);
      // Legit monetized wording: bare admin is fine.
      expect(
          isImpersonatingListingTitle(
              'Monetized page, admin role included'),
          isFalse);
      expect(isImpersonatingListingTitle('Mythic account'), isFalse);
      expect(
          isImpersonatingListingDescription(
              'Pay my KPay first, then chat'),
          isTrue);
      expect(
          isImpersonatingListingDescription(
              'TrustPay official escrow, send money'),
          isTrue);
      expect(
          isImpersonatingListingDescription(
              'Owner and admin role transfer, clean bind'),
          isFalse);
      // isValidListing mirrors the rules.
      AccountListing listing({String title = 'Alt account',
              String description = 'Clean bind'}) =>
          AccountListing(
            id: '',
            sellerId: 'seller1',
            sellerName: 'Seller',
            category: 'game',
            platform: 'MLBB',
            title: title,
            description: description,
            priceMmk: 50000,
            createdAt: DateTime.utc(2026, 12, 20),
          );
      expect(FirestoreAccountListingsService.isValidListing(listing()),
          isTrue);
      expect(
          FirestoreAccountListingsService.isValidListing(
              listing(title: 'Admin Gary KPay')),
          isFalse);
      expect(
          FirestoreAccountListingsService.isValidListing(
              listing(description: 'send to my kbzpay')),
          isFalse);
    });

    test('stored legacy names sanitize in models', () {
      final listing = Listing.fromMap({
        'id': 'l1',
        'agentId': 'a1',
        'agentName': 'ko@example.com',
        'currency': 'USD',
        'sellPrice': 5359,
        'buyPrice': 5253,
        'minAmount': 10,
        'maxAmount': 100,
      });
      expect(listing.agentName, 'Agent');
      final account = AccountListing.fromMap({
        'id': 'acc1',
        'sellerId': 's1',
        'sellerName': 'Аdmin Gary',
        'priceMmk': 1000,
      });
      expect(account.sellerName, 'Seller');
      final order = Order.fromMap({
        'listingId': 'l1',
        'agentId': 'a1',
        'agentName': 'admin@example.com',
        'currency': 'USD',
        'price': 5359,
        'amount': 10,
      }, docId: 'o1');
      expect(order.agentName, 'Agent');
    });
  });

  group('TTL stamps', () {
    test('expiresAt is ~30 days out', () {
      final now = DateTime.utc(2026, 12, 20, 10);
      expect(ttlExpiresAt(now).toDate().toUtc(),
          now.add(const Duration(days: 30)));
      final live = ttlExpiresAt().toDate();
      final drift = live.difference(DateTime.now().toUtc()).inDays;
      expect(drift, inInclusiveRange(29, 30));
    });
  });

  group('account reserve via HTTPS function', () {
    FirestoreAccountListingsService service(
      MockClient client, {
      String? token = 'tok123',
      Duration timeout = const Duration(seconds: 5),
      String Function()? requestIds,
    }) =>
        FirestoreAccountListingsService(
          httpClient: client,
          idTokenProvider: () async => token,
          reserveTimeout: timeout,
          requestIdGenerator: requestIds,
        );

    test('200: contract shape, bearer token, order returned', () async {
      http.Request? seen;
      final client = MockClient((request) async {
        seen = request;
        return http.Response(jsonEncode({'orderId': 'ord9'}), 200);
      });
      final placed =
          await service(client).reserveAndCreateOrder(_accountOrder());
      expect(placed.id, 'ord9');
      expect(placed.status, 'pending_agent');
      expect(placed.isAccount, isTrue);
      expect(seen!.url.toString(),
          'https://asia-southeast1-monaddailynews.cloudfunctions.net/'
          'reserveAccountOrder');
      expect(seen!.headers['Authorization'], 'Bearer tok123');
      final body = jsonDecode(seen!.body) as Map<String, dynamic>;
      expect(body.keys.toSet(),
          {'listingId', 'requestId', 'expectedPriceMmk'});
      expect(body['listingId'], 'acc1');
      // Re-audit2 price pin: the price the buyer saw.
      expect(body['expectedPriceMmk'], 150000);
      // Secure-random requestId: 32 hex chars.
      expect(body['requestId'],
          matches(RegExp(r'^[0-9a-f]{32}$')));
    });

    test('no token: unauthenticated, no request sent', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });
      await expectLater(
        service(client, token: null)
            .reserveAndCreateOrder(_accountOrder()),
        throwsA(isA<AccountReserveException>()
            .having((e) => e.code, 'code', 'unauthenticated')),
      );
      expect(calls, 0);
    });

    test('error JSON maps to localized codes', () async {
      Future<String> codeFor(int status, String error) async {
        final client = MockClient((_) async =>
            http.Response(jsonEncode({'error': error}), status));
        try {
          await service(client).reserveAndCreateOrder(_accountOrder());
          return 'none';
        } on AccountReserveException catch (e) {
          return e.code;
        }
      }

      expect(await codeFor(409, 'Listing is no longer available'),
          'unavailable');
      expect(await codeFor(404, 'Listing not found'), 'unavailable');
      expect(await codeFor(400, 'You cannot buy your own listing'),
          'own_listing');
      expect(await codeFor(401, 'Unauthenticated'), 'unauthenticated');
      expect(await codeFor(500, 'boom'), 'server');
    });

    test('timeout keeps requestId for idempotent retry', () async {
      final bodies = <Map<String, dynamic>>[];
      var attempt = 0;
      final client = MockClient((request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        attempt++;
        if (attempt == 1) {
          await Future<void>.delayed(
              const Duration(milliseconds: 300));
        }
        return http.Response(jsonEncode({'orderId': 'ord1'}), 200);
      });
      final svc = service(client,
          timeout: const Duration(milliseconds: 50));
      await expectLater(
        svc.reserveAndCreateOrder(_accountOrder()),
        throwsA(isA<AccountReserveException>()
            .having((e) => e.code, 'code', 'timeout')),
      );
      final placed = await svc.reserveAndCreateOrder(_accountOrder());
      expect(placed.id, 'ord1');
      expect(bodies[0]['requestId'], bodies[1]['requestId']);
    });

    test('network error code; definitive error ends attempt',
        () async {
      final bodies = <Map<String, dynamic>>[];
      var n = 0;
      final client = MockClient((request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        n++;
        if (n == 1) throw http.ClientException('offline');
        return http.Response(
            jsonEncode({'error': 'no longer available'}), 409);
      });
      var seq = 0;
      final svc = service(client, requestIds: () => 'req-${seq++}');
      await expectLater(
        svc.reserveAndCreateOrder(_accountOrder()),
        throwsA(isA<AccountReserveException>()
            .having((e) => e.code, 'code', 'network')),
      );
      // Retry reuses the id (uncertain outcome)…
      await expectLater(svc.reserveAndCreateOrder(_accountOrder()),
          throwsA(isA<AccountReserveException>()));
      expect(bodies[0]['requestId'], bodies[1]['requestId']);
      // …but after the definitive 409 a new attempt gets a
      // fresh id.
      await expectLater(svc.reserveAndCreateOrder(_accountOrder()),
          throwsA(isA<AccountReserveException>()));
      expect(bodies[2]['requestId'], isNot(bodies[1]['requestId']));
    });
  });

  testWidgets('seller image never auto-loads; tap to view',
      (tester) async {
    final listing = AccountListing(
      id: 'acc1',
      sellerId: 'seller1',
      sellerName: 'Ko Zaw',
      category: 'game',
      platform: 'Mobile Legends',
      title: 'Mythic account',
      description: 'Clean bind.',
      priceMmk: 150000,
      imageUrl: 'https://tracker.example.com/pixel.png',
      createdAt: DateTime.utc(2026, 12, 20),
    );
    await tester.pumpWidget(MaterialApp(
      theme: TpTheme.light(),
      home: Scaffold(
        body: AccountListingCard(
          l10n: const L10n(false),
          listing: listing,
          isMine: false,
          canDelete: false,
          onBuy: () {},
          onDelete: () {},
          onMarkSold: () {},
        ),
      ),
    ));
    await tester.pump();
    // No image request/widget until the viewer chooses.
    expect(find.byType(Image), findsNothing);
    expect(find.byKey(const ValueKey('accountThumbTap_acc1')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('accountThumbTap_acc1')));
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
  });

  group('dispute resolve UI matrix', () {
    Widget wrap(_RecordingOrders orders, Order order,
        {required String uid, bool admin = false}) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
              value: FakeAuthService(
                  signedIn: true, uidValue: uid, admin: admin)),
          Provider<OrdersService>.value(value: orders),
          ChangeNotifierProvider<RatesStore>.value(
              value: RatesStore(
                  initialRates: LiveRates(
            updatedAt: DateTime.now(),
            rates: const [
              CurrencyRate(
                  code: 'THB', buy: 157.59, sell: 159.56, decimals: 2)
            ],
            isLive: true,
          ))),
        ],
        child: MaterialApp(
          theme: TpTheme.light(),
          builder: (context, child) =>
              LanguageScope(myanmar: true, child: child!),
          home: PushedEscrowScreen(
            l10n: const L10n(true),
            order: order,
            orderId: 'order1',
            myanmar: true,
            onLanguageChanged: (_) {},
          ),
        ),
      );
    }

    Future<void> pump(WidgetTester tester, Widget w,
        {double height = 844}) async {
      tester.view.physicalSize = Size(390, height);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(w);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('admin disputed: resolve row, no plain Close, '
        'golden Myanmar 390', (tester) async {
      final orders = _RecordingOrders();
      await pump(
          tester,
          wrap(orders, _order('disputed'),
              uid: 'admin1', admin: true));
      expect(find.byKey(const ValueKey('resolveCompletedButton')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('resolveCancelledButton')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('resolveRefundedButton')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('closeOrderButton')),
          findsNothing);
      expect(find.byKey(const ValueKey('disputeButton')), findsNothing);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/escrow_dispute_resolve_my_390.png'),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('non-admin disputed sees no resolve buttons',
        (tester) async {
      final orders = _RecordingOrders();
      for (final uid in ['buyer1', 'agent1', 'stranger']) {
        await pump(
            tester, wrap(orders, _order('disputed'), uid: uid));
        expect(find.byKey(const ValueKey('resolveCompletedButton')),
            findsNothing,
            reason: uid);
        expect(find.byKey(const ValueKey('adminCancelButton')),
            findsNothing,
            reason: uid);
      }
    });

    testWidgets('account disputed labels: sold vs listing returns; '
        'refund dialog cancel then confirm', (tester) async {
      final orders = _RecordingOrders();
      await pump(
          tester,
          wrap(orders, _order('disputed', type: 'account'),
              uid: 'admin1', admin: true),
          height: 1200);
      expect(find.text('ပြီးစီးရန် — အကောင့် ရောင်းပြီးဟု မှတ်ရန်'),
          findsOneWidget);
      expect(find.text('ပယ်ဖျက်ရန် — Listing ပြန်တက်မယ်'),
          findsOneWidget);
      expect(find.text('ငွေပြန်အမ်းရန် — Listing ပြန်တက်မယ်'),
          findsOneWidget);
      await tester.tap(
          find.byKey(const ValueKey('resolveRefundedButton')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Listing က ရောင်းရန် ပြန်တက်လာပါမယ်'),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('resolveCancel')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(orders.updates, isEmpty);
      await tester.tap(
          find.byKey(const ValueKey('resolveRefundedButton')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('resolveConfirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(orders.updates, [('order1', 'refunded')]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('admin resolve completed and cancelled outcomes',
        (tester) async {
      for (final (key, to) in [
        ('resolveCompletedButton', 'completed'),
        ('resolveCancelledButton', 'cancelled'),
      ]) {
        final orders = _RecordingOrders();
        // Unmount first: same-tree repump keeps the previous
        // outcome's status override.
        await tester.pumpWidget(const SizedBox.shrink());
        await pump(
            tester,
            wrap(orders, _order('disputed'),
                uid: 'admin1', admin: true));
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const ValueKey('resolveConfirm')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(orders.updates, [('order1', to)], reason: key);
      }
    });

    testWidgets('admin cancel: paid/confirmed only, not agent_sent '
        'or pending; buyer never', (tester) async {
      final orders = _RecordingOrders();
      for (final status in ['paid', 'confirmed']) {
        await pump(tester,
            wrap(orders, _order(status), uid: 'admin1', admin: true));
        expect(find.byKey(const ValueKey('adminCancelButton')),
            findsOneWidget,
            reason: status);
        // Close stays available alongside.
        expect(find.byKey(const ValueKey('closeOrderButton')),
            findsOneWidget,
            reason: status);
      }
      for (final status in [
        'pending_agent',
        'pending_payment',
        'agent_sent',
        'completed',
      ]) {
        await pump(tester,
            wrap(orders, _order(status), uid: 'admin1', admin: true));
        expect(find.byKey(const ValueKey('adminCancelButton')),
            findsNothing,
            reason: status);
      }
      await pump(tester, wrap(orders, _order('paid'), uid: 'buyer1'));
      expect(find.byKey(const ValueKey('adminCancelButton')),
          findsNothing);
      // Confirm flow cancels.
      await pump(tester,
          wrap(orders, _order('paid'), uid: 'admin1', admin: true));
      await tester.tap(find.byKey(const ValueKey('adminCancelButton')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('resolveConfirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(orders.updates, [('order1', 'cancelled')]);
      expect(tester.takeException(), isNull);
    });
  });
}
