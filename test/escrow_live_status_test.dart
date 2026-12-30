import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/escrow_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/chat_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

/// Gary 2026-12-19: admin closed an order and only admin's
/// chat locked — buyer/agent chats stayed open and typeable
/// until they went back. Escrow must stream the order doc so
/// every participant's card/input updates live.
class _FakeAuth extends ChangeNotifier implements AuthService {
  _FakeAuth(this.fakeUid);
  final String fakeUid;
  @override
  User? get currentUser => null;
  @override
  String? get uid => fakeUid;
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

class _LiveOrders implements OrdersService {
  final controller = StreamController<Order?>.broadcast();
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
  Stream<Order?> watchOrder(String orderId) => controller.stream;
  @override
  Future<void> updateOrderStatus(String orderId, String status,
      {String? cancelReason}) async {}
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => 'sent';
}

class _FixedChat extends ChatService {
  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) =>
      Stream.value(const []);
  @override
  Future<void> sendMessage(String orderId,
      {required String senderId,
      required String senderRole,
      required String senderName,
      required String text}) async {}
}

Order _order(String status) => Order(
      listing: Listing(
        id: 'l1',
        agentId: 'agent-1',
        agentName: 'Test Agent',
        currency: 'THB',
        sellPrice: 650,
        buyPrice: 660,
        minAmount: 100,
        maxAmount: 100000,
        createdAt: DateTime.utc(2026, 12, 19),
      ),
      direction: 'buy',
      amount: 650,
      payMmk: 101000,
      id: 'order1',
      buyerId: 'buyer-1',
      agentId: 'agent-1',
      status: status,
      createdAt: DateTime.now(),
    );

Widget _wrap(String uid, _LiveOrders orders, Order order) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(value: _FakeAuth(uid)),
      Provider<OrdersService>.value(value: orders),
      Provider<ChatService>.value(value: _FixedChat()),
      ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
    ],
    child: MaterialApp(
      theme: TpTheme.light(),
      home: PushedEscrowScreen(
        l10n: const L10n(false),
        order: order,
        orderId: 'order1',
        myanmar: false,
        onLanguageChanged: (_) {},
      ),
    ),
  );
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
  await load('MaterialIcons', '$m/MaterialIcons-Regular.otf');
}

void main() {
  setUpAll(_loadFonts);
  testWidgets('admin close locks buyer and agent chats live',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    for (final uid in ['buyer-1', 'agent-1']) {
      final orders = _LiveOrders();
      await tester.pumpWidget(
          _wrap(uid, orders, _order('pending_payment')));
      await tester.pump();
      var input = tester
          .widget<TextField>(find.byKey(const ValueKey('chatInput')));
      expect(input.enabled, isTrue, reason: uid);
      // Admin closes from another device.
      orders.controller.add(_order('completed'));
      await tester.pump();
      await tester.pump();
      input = tester
          .widget<TextField>(find.byKey(const ValueKey('chatInput')));
      expect(input.enabled, isFalse, reason: uid);
      expect(find.byKey(const ValueKey('chatClosedLine')),
          findsOneWidget, reason: uid);
      expect(find.text('Completed'), findsOneWidget, reason: uid);
      await orders.controller.close();
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('live confirm removes agent Confirm/Reject',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final orders = _LiveOrders();
    await tester.pumpWidget(
        _wrap('agent-1', orders, _order('pending_agent')));
    await tester.pump();
    expect(find.byKey(const ValueKey('agentConfirmButton')),
        findsOneWidget);
    orders.controller.add(_order('pending_payment'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('agentConfirmButton')),
        findsNothing);
    expect(find.byKey(const ValueKey('agentRejectButton')),
        findsNothing);
    await orders.controller.close();
  });
}
