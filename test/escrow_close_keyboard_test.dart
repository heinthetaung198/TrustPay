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

/// Gary 2026-12-14: (1) Admin close-order button in escrow chat
/// after buy/sell completes; (2) phone keyboard must not cover
/// chat messages/input.
class _FakeAuth extends ChangeNotifier implements AuthService {
  _FakeAuth({required this.fakeUid, this.admin = false});
  final String fakeUid;
  final bool admin;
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
  bool get isAdmin => admin;
  @override
  Stream<String> get roleStream =>
      Stream.value(admin ? 'admin' : 'user');
  @override
  String get currentRole => admin ? 'admin' : 'user';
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
  final List<(String, String)> updates = [];
  Object? error;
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
  Future<void> updateOrderStatus(String orderId, String status, {String? cancelReason}) async {
    if (error != null) throw error!;
    updates.add((orderId, status));
  }
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => 'sent';
}

class _FixedChat extends ChatService {
  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) =>
      Stream.value([
        for (var i = 0; i < 25; i++)
          ChatMessage('message $i', false, '10:03',
              senderId: 'agent-1',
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

Order _order({String status = 'pending_payment'}) => Order(
      listing: Listing(
        id: 'l1',
        agentId: 'agent-1',
        agentName: 'Test Agent',
        currency: 'THB',
        sellPrice: 650,
        buyPrice: 660,
        minAmount: 100,
        maxAmount: 100000,
        createdAt: DateTime.utc(2026, 12, 14),
      ),
      direction: 'buy',
      amount: 650,
      payMmk: 101000,
      id: 'order1',
      buyerId: 'buyer-1',
      agentId: 'agent-1',
      status: status,
    );

Widget _wrap({
  required _FakeAuth auth,
  required _FakeOrders orders,
  Order? order,
  bool myanmar = false,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(value: auth),
      Provider<OrdersService>.value(value: orders),
      Provider<ChatService>.value(value: _FixedChat()),
      ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
    ],
    child: MaterialApp(
      theme: TpTheme.light(),
      home: PushedEscrowScreen(
        l10n: L10n(myanmar),
        order: order ?? _order(),
        orderId: 'order1',
        myanmar: myanmar,
        onLanguageChanged: (_) {},
      ),
    ),
  );
}

Future<void> _pump(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetViewInsets);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('admin sees Close, confirm closes and locks chat',
      (tester) async {
    final orders = _FakeOrders();
    await _pump(
        tester,
        _wrap(
            auth: _FakeAuth(fakeUid: 'admin-1', admin: true),
            orders: orders));
    expect(find.byKey(const ValueKey('closeOrderButton')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderStatusChip')), findsOneWidget);
    expect(find.text('Pending payment'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('closeOrderButton')));
    await tester.pumpAndSettle();
    expect(find.text('Close this order?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('closeOrderConfirm')));
    await tester.pumpAndSettle();

    expect(orders.updates, [('order1', 'completed')]);
    expect(find.byKey(const ValueKey('closeOrderButton')), findsNothing);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.byKey(const ValueKey('chatClosedLine')), findsOneWidget);
    final input = tester.widget<TextField>(
        find.byKey(const ValueKey('chatInput')));
    expect(input.enabled, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('user and agent do not see Close button', (tester) async {
    for (final uid in ['buyer-1', 'agent-1']) {
      await _pump(tester,
          _wrap(auth: _FakeAuth(fakeUid: uid), orders: _FakeOrders()));
      expect(find.byKey(const ValueKey('closeOrderButton')), findsNothing,
          reason: uid);
      final input = tester.widget<TextField>(
          find.byKey(const ValueKey('chatInput')));
      expect(input.enabled, isTrue, reason: uid);
    }
  });

  testWidgets('close failure is visible with error code, chat stays open',
      (tester) async {
    final orders = _FakeOrders()
      ..error = FirebaseException(
          plugin: 'cloud_firestore', code: 'permission-denied');
    await _pump(
        tester,
        _wrap(
            auth: _FakeAuth(fakeUid: 'admin-1', admin: true),
            orders: orders));
    await tester.tap(find.byKey(const ValueKey('closeOrderButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('closeOrderConfirm')));
    await tester.pumpAndSettle();
    expect(find.textContaining('permission-denied'), findsOneWidget);
    expect(find.byKey(const ValueKey('closeOrderButton')), findsOneWidget);
    expect(find.byKey(const ValueKey('chatClosedLine')), findsNothing);
  });

  testWidgets('already completed: no Close, input disabled',
      (tester) async {
    await _pump(
        tester,
        _wrap(
            auth: _FakeAuth(fakeUid: 'admin-1', admin: true),
            orders: _FakeOrders(),
            order: _order(status: 'completed')));
    expect(find.byKey(const ValueKey('closeOrderButton')), findsNothing);
    expect(find.byKey(const ValueKey('chatClosedLine')), findsOneWidget);
    final input = tester.widget<TextField>(
        find.byKey(const ValueKey('chatInput')));
    expect(input.enabled, isFalse);
  });

  testWidgets(
      'keyboard 300px at 390x844: input above keyboard, '
      'latest message visible, no overflow (EN + Myanmar)',
      (tester) async {
    for (final myanmar in [false, true]) {
      await _pump(
          tester,
          _wrap(
              auth: _FakeAuth(fakeUid: 'buyer-1'),
              orders: _FakeOrders(),
              myanmar: myanmar));
      // Simulate the phone keyboard opening.
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();

      final inputRect =
          tester.getRect(find.byKey(const ValueKey('chatInput')));
      // Input sits directly above the 300px keyboard.
      expect(inputRect.bottom, lessThanOrEqualTo(844 - 300 + 16),
          reason: 'myanmar=$myanmar input $inputRect');
      expect(inputRect.top, greaterThan(0));
      // Compact escrow summary keeps amount/total visible.
      expect(find.byKey(const ValueKey('escrowCompactSummary')),
          findsOneWidget);
      // Latest message is laid out above the input, not under
      // the keyboard.
      final lastRect = tester.getRect(find.text('message 24'));
      expect(lastRect.bottom, lessThanOrEqualTo(inputRect.top + 1),
          reason: 'myanmar=$myanmar last $lastRect input $inputRect');
      expect(lastRect.top, greaterThanOrEqualTo(0));
      expect(tester.takeException(), isNull,
          reason: 'myanmar=$myanmar overflow');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    }
  });
}
