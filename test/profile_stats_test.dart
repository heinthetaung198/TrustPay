import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/screens/profile_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/services/telegram_service.dart';
import 'package:trustpay/widgets.dart';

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

class _FakeAuth extends ChangeNotifier implements AuthService {
  _FakeAuth(this.role);
  final String role;
  @override
  User? get currentUser => null;
  @override
  String? get uid => 'me';
  @override
  Stream<User?> get authStateChanges => Stream.value(null);
  @override
  Future<void> signInWithGoogle() async {}
  @override
  Future<void> signOut() async {}
  @override
  bool get isSignedIn => true;
  @override
  bool get isAdmin => role == 'admin';
  @override
  Stream<String> get roleStream => Stream.value(role);
  @override
  String get currentRole => role;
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

class _FakeOrders implements OrdersService {
  List<Order> orders = [];
  @override
  Future<String> createOrder(Order order) async => 'o1';
  @override
  Stream<List<Order>> watchOrdersForBuyer(String uid) =>
      Stream.value(orders);
  @override
  Stream<List<Order>> watchOrdersForAgent(String uid) =>
      Stream.value(orders);
  @override
  Stream<List<Order>> watchAllOrders() => Stream.value(orders);
  @override
  Stream<Order?> watchOrder(String orderId) => Stream.value(null);
  @override
  Future<void> updateOrderStatus(String orderId, String status, {String? cancelReason}) async {}
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => 'sent';
}

class _StreamOrders implements OrdersService {
  _StreamOrders(this.controller);
  final StreamController<List<Order>> controller;
  @override
  Future<String> createOrder(Order order) async => 'o1';
  @override
  Stream<List<Order>> watchOrdersForBuyer(String uid) => controller.stream;
  @override
  Stream<List<Order>> watchOrdersForAgent(String uid) => controller.stream;
  @override
  Stream<List<Order>> watchAllOrders() => controller.stream;
  @override
  Stream<Order?> watchOrder(String orderId) => Stream.value(null);
  @override
  Future<void> updateOrderStatus(String orderId, String status, {String? cancelReason}) async {}
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => 'sent';
}

class _FakeTelegram extends TelegramService {
  @override
  Stream<TelegramLink?> watchLink(String uid) =>
      Stream.value(const TelegramLink(username: 'gary'));
  @override
  Future<String> createLinkCode(String uid) async => 'code';
  @override
  Future<void> disconnect(String uid) async {}
}

/// Old Firestore order shape: no type/title/category, THB buy.
Order _oldThbOrder(String id, Map<String, dynamic> extra) =>
    Order.fromMap({
      'listingId': 'l1',
      'agentId': 'agent-uid',
      'agentName': 'heinlay lay06',
      'buyerId': 'buyer-uid',
      'currency': 'THB',
      'direction': 'buy',
      'price': 650,
      'amount': 650.0,
      'exchangeMmk': 100000,
      'feeMmk': 1000,
      'totalMmk': 101000,
      'status': 'completed',
      'createdAt': Timestamp.fromDate(DateTime(2026, 12, 14, 0, 30)),
      ...extra,
    }, docId: id);

Order _order(String id,
        {String buyerId = 'me',
        String agentId = 'agent-1',
        String direction = 'buy',
        String status = 'completed',
        int exchange = 100000,
        String type = 'money',
        String title = ''}) =>
    Order(
      listing: Listing(
        id: 'l-$id',
        agentId: agentId,
        agentName: 'Agent',
        currency: type == 'account' ? 'MMK' : 'USD',
        sellPrice: 5359,
        buyPrice: 5253,
        minAmount: 10,
        maxAmount: 1000,
        createdAt: DateTime.utc(2026, 12, 14),
      ),
      direction: direction,
      amount: 20,
      id: id,
      buyerId: buyerId,
      agentId: agentId,
      status: status,
      createdAt: DateTime.utc(2026, 12, 17),
      storedExchangeMmk: exchange,
      storedFeeMmk: (exchange * 0.01).round(),
      storedTotalMmk: exchange + (exchange * 0.01).round(),
      type: type,
      title: title,
      category: type == 'account' ? 'game' : '',
    );

List<Order> _sample() => [
      _order('1', exchange: 100000),
      _order('2', direction: 'sell', exchange: 50000),
      _order('3',
          buyerId: 'other',
          agentId: 'me',
          type: 'account',
          title: 'MLBB account',
          exchange: 80000),
      _order('4', status: 'pending_agent', exchange: 999999),
      _order('5', status: 'cancelled', exchange: 888888),
    ];

void main() {
  setUpAll(_loadFonts);

  group('computeProfileStats', () {
    test('user: bought/sold incl account sale, completed only', () {
      final s = computeProfileStats(_sample(), 'me', 'user');
      expect(s.boughtMmk, 100000);
      expect(s.soldMmk, 130000); // 50k money sell + 80k account sale
      expect(s.completedCount, 3);
      expect(s.openCount, 1);
      expect(s.feesMmk, 1500);
      expect(s.cancelledCount, 1);
    });
    test('agent: traded volume + as-buyer separate', () {
      final orders = [
        _order('1', buyerId: 'other', agentId: 'me', exchange: 200000),
        _order('2', buyerId: 'me', agentId: 'x', exchange: 30000),
        _order('3',
            buyerId: 'other',
            agentId: 'me',
            status: 'pending_payment',
            exchange: 777777),
      ];
      final s = computeProfileStats(orders, 'me', 'agent');
      expect(s.tradedMmk, 200000);
      expect(s.completedCount, 1);
      expect(s.asBuyerMmk, 30000);
      expect(s.asBuyerCount, 1);
      expect(s.openCount, 1);
      expect(s.agentSoldMmk, 200000);
      expect(s.agentBoughtMmk, 0);
      expect(s.successRate, 1.0);
    });
    test('admin: platform volume + fees, completed only', () {
      final s = computeProfileStats(_sample(), 'me', 'admin');
      expect(s.tradedMmk, 230000);
      expect(s.feesMmk, 2300);
      expect(s.completedCount, 3);
      expect(s.openCount, 1);
      expect(s.cancelledCount, 1);
      expect(s.moneyMmk, 150000);
      expect(s.accountMmk, 80000);
      expect(s.currencyMmk, {'USD': 150000});
    });
    test('monthlyVolume last 6 months anchored on latest', () {
      final months = monthlyVolume(_sample(), uid: 'me', role: 'user');
      expect(months.length, 6);
      expect(months.last.$2, 230000);
      expect(months.first.$2, 0);
    });
  });

  group('Finance dashboard UI Myanmar 390', () {
    for (final role in ['admin', 'agent', 'user']) {
      testWidgets('$role finance dashboard, no overflow', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        final orders = _FakeOrders()..orders = _sample();
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(
                value: _FakeAuth(role)),
            Provider<OrdersService>.value(value: orders),
          ],
          child: MaterialApp(
            theme: TpTheme.light(),
            home: Scaffold(
              body: ProfileScreen(
                  l10n: const L10n(true),
                  onOpenOrders: () {},
                  onLanguageChanged: (_) {}),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('profileStatsCard')),
            findsNothing);
        if (role == 'admin') {
          await expectLater(find.byType(MaterialApp),
              matchesGoldenFile('goldens/profile_clean_my_390.png'));
        }
        await tester.tap(find.byKey(const ValueKey('financeSubTab')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('profileStatsCard')),
            findsOneWidget);
        expect(find.byKey(const ValueKey('financeMonthlyCard')),
            findsOneWidget);
        expect(tester.takeException(), isNull);
        await expectLater(find.byType(MaterialApp),
            matchesGoldenFile('goldens/finance_${role}_my_390.png'));
      });
    }
  });

  group('Profile grey-screen regression (Gary phone 2026-12-18)', () {
    testWidgets(
        'admin EN, Telegram connected, old + malformed orders render',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final controller = StreamController<List<Order>>.broadcast();
      addTearDown(controller.close);
      final orders = _FakeOrders();
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
              value: _FakeAuth('admin')),
          Provider<OrdersService>.value(value: _StreamOrders(controller)),
          Provider<TelegramService>.value(value: _FakeTelegram()),
        ],
        child: MaterialApp(
          theme: TpTheme.light(),
          home: Scaffold(
            body: ProfileScreen(
                l10n: const L10n(false),
                onOpenOrders: () {},
                onLanguageChanged: (_) {}),
          ),
        ),
      ));
      await tester.pump();
      // Real Firestore stream emits after first frame. Second
      // order is malformed legacy data: price 0, no stored MMK
      // snapshot -> THB unitMmk Infinity; this used to throw
      // Infinity-toInt in build and grey the whole Profile tab.
      controller.add([
        _oldThbOrder('abcAGCmJu', {}),
        _oldThbOrder('malformed', {
          'price': 0,
          'exchangeMmk': null,
          'feeMmk': null,
          'totalMmk': null,
        }),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Telegram connected'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('financeSubTab')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('profileStatsCard')),
          findsOneWidget);
      expect(find.text('Finance'), findsWidgets);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/finance_admin_en_390.png'));
      expect(orders.orders, isEmpty); // fake unused guard
    });

    testWidgets('malformed variants + dup ids + big text, no grey',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final oldBuilder = ErrorWidget.builder;
      installTpErrorWidget();
      final orders = _FakeOrders()
        ..orders = [
          _oldThbOrder('dup', {}),
          _oldThbOrder('dup', {}),
          _oldThbOrder('', {'amount': double.nan, 'price': null}),
          _oldThbOrder('huge', {
            'amount': 1e12,
            'exchangeMmk': 999999999,
            'totalMmk': 1009999999,
            'createdAt': null,
            'direction': 'weird',
            'currency': 'XXX',
            'status': 'completed',
          }),
          _order('acct',
              buyerId: 'other',
              agentId: 'me',
              type: 'account',
              title: 'Very long account title ' * 10,
              exchange: 80000),
        ];
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
              value: _FakeAuth('admin')),
          Provider<OrdersService>.value(value: orders),
          Provider<TelegramService>.value(value: _FakeTelegram()),
        ],
        child: MaterialApp(
          theme: TpTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(
            body: ProfileScreen(
                l10n: const L10n(false),
                onOpenOrders: () {},
                onLanguageChanged: (_) {}),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('financeSubTab')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('profileStatsCard')),
          findsOneWidget);
      expect(find.text('Finance'), findsWidgets);
      ErrorWidget.builder = oldBuilder;
    });

    testWidgets('throwing section degrades, tab stays usable',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final oldBuilder = ErrorWidget.builder;
      installTpErrorWidget();
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
              value: _FakeAuth('admin')),
          Provider<OrdersService>.value(value: _ThrowingOrders()),
          Provider<TelegramService>.value(value: _FakeTelegram()),
        ],
        child: MaterialApp(
          theme: TpTheme.light(),
          home: Scaffold(
            body: ProfileScreen(
                l10n: const L10n(false),
                onOpenOrders: () {},
                onLanguageChanged: (_) {}),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Telegram connected'), findsOneWidget);
      expect(find.text('My Orders'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('financeSubTab')));
      await tester.pumpAndSettle();
      expect(find.text('Something went wrong. Please try again.'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      ErrorWidget.builder = oldBuilder;
    });

    testWidgets('ErrorWidget is a bounded card, not full grey',
        (tester) async {
      final oldBuilder = ErrorWidget.builder;
      installTpErrorWidget();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(children: [
            const Text('above'),
            Builder(builder: (_) => throw StateError('boom')),
            const Text('below'),
          ]),
        ),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey('tpErrorCard')), findsOneWidget);
      expect(find.text('above'), findsOneWidget);
      final size =
          tester.getSize(find.byKey(const ValueKey('tpErrorCard')));
      expect(size.height, lessThan(100));
      tester.takeException();
      ErrorWidget.builder = oldBuilder;
    });
  });
}

class _ThrowingOrders implements OrdersService {
  @override
  Future<String> createOrder(Order order) async => 'o1';
  @override
  Stream<List<Order>> watchOrdersForBuyer(String uid) =>
      throw StateError('boom');
  @override
  Stream<List<Order>> watchOrdersForAgent(String uid) =>
      throw StateError('boom');
  @override
  Stream<List<Order>> watchAllOrders() => throw StateError('boom');
  @override
  Stream<Order?> watchOrder(String orderId) => Stream.value(null);
  @override
  Future<void> updateOrderStatus(String orderId, String status, {String? cancelReason}) async {}
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => 'sent';
}
