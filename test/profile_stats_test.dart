import 'dart:io';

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
  Future<void> updateOrderStatus(String orderId, String status) async {}
}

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
    });
    test('admin: platform volume + fees, completed only', () {
      final s = computeProfileStats(_sample(), 'me', 'admin');
      expect(s.tradedMmk, 230000);
      expect(s.feesMmk, 2300);
      expect(s.completedCount, 3);
      expect(s.openCount, 1);
    });
  });

  group('Profile stats UI Myanmar 390', () {
    for (final role in ['admin', 'agent', 'user']) {
      testWidgets('$role stats + history, no overflow', (tester) async {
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
            findsOneWidget);
        expect(tester.takeException(), isNull);
        await expectLater(find.byType(MaterialApp),
            matchesGoldenFile('goldens/profile_${role}_my_390.png'));
      });
    }
  });
}
