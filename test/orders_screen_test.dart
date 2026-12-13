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
import 'package:trustpay/screens/orders_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/chat_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

/// Orders tab role scoping (Gary's spec): admin sees ALL orders,
/// agent sees incoming + own-as-buyer merged/deduped, user sees
/// own, signed out sees a sign-in prompt. Tapping opens the
/// escrow chat. Stream errors surface, never a silent empty list.
class _FakeAuth extends ChangeNotifier implements AuthService {
  _FakeAuth({this.signedIn = true, this.role = 'user', this.admin = false});
  final bool signedIn;
  final String role;
  final bool admin;
  @override
  User? get currentUser => null;
  @override
  String? get uid => signedIn ? 'me-1' : null;
  @override
  Stream<User?> get authStateChanges => Stream.value(null);
  @override
  Future<void> signInWithGoogle() async {}
  @override
  Future<void> signOut() async {}
  @override
  bool get isSignedIn => signedIn;
  @override
  bool get isAdmin => admin;
  @override
  Stream<String> get roleStream => Stream.value(role);
  @override
  String get currentRole => role;
}

class _FakeOrders implements OrdersService {
  List<Order> buyer = [];
  List<Order> agent = [];
  List<Order> all = [];
  Object? error;
  @override
  Future<String> createOrder(Order order) async => 'order1';
  Stream<List<Order>> _stream(List<Order> orders) =>
      error != null ? Stream.error(error!) : Stream.value(orders);
  @override
  Stream<List<Order>> watchOrdersForBuyer(String uid) => _stream(buyer);
  @override
  Stream<List<Order>> watchOrdersForAgent(String uid) => _stream(agent);
  @override
  Stream<List<Order>> watchAllOrders() => _stream(all);
  @override
  Future<void> updateOrderStatus(String orderId, String status) async {}
}

class _FailingChat extends ChatService {
  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) =>
      Stream.error(Exception('permission-denied'));
  @override
  Future<void> sendMessage(String orderId,
      {required String senderId,
      required String senderRole,
      required String senderName,
      required String text}) async {
    throw Exception('permission-denied');
  }
}

Order _order(String id, {DateTime? createdAt, String agentId = 'agent-1'}) =>
    Order(
      listing: Listing(
        id: 'l-$id',
        agentId: agentId,
        agentName: 'Agent $id',
        currency: 'USD',
        sellPrice: 5359,
        buyPrice: 5253,
        minAmount: 10,
        maxAmount: 1000,
        createdAt: DateTime.utc(2026, 12, 14),
      ),
      direction: 'buy',
      amount: 10,
      payMmk: 54126,
      id: id,
      buyerId: 'buyer-1',
      agentId: agentId,
      createdAt: createdAt,
    );


/// Real fonts so text measures like a phone (the Ahem test font
/// overflows rows that fit on a real device). Loaded ONCE in
/// setUpAll — FontLoader inside testWidgets hangs on this VM.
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

const _l10n = L10n(false);

Widget _wrap(Widget child, {_FakeAuth? auth, _FakeOrders? orders}) {
  return MultiProvider(
    providers: [
      if (auth != null) ChangeNotifierProvider<AuthService>.value(value: auth),
      if (orders != null) Provider<OrdersService>.value(value: orders),
      ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
    ],
    child: MaterialApp(
        theme: TpTheme.light(), home: Scaffold(body: child)),
  );
}

Future<void> _pump(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

OrdersScreen _screen() => OrdersScreen(
    l10n: _l10n, myanmar: false, onLanguageChanged: (_) {});

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  test('mergeOrders dedupes by id and sorts newest first', () {
    final older = _order('a', createdAt: DateTime.utc(2026, 12, 13));
    final newer = _order('b', createdAt: DateTime.utc(2026, 12, 14));
    final noTime = _order('c');
    final merged = mergeOrders([older, newer], [newer, noTime]);
    expect(merged.map((o) => o.id).toList(), ['b', 'a', 'c']);
  });

  testWidgets('signed out: sign-in prompt, no crash', (tester) async {
    await _pump(
        tester,
        _wrap(_screen(),
            auth: _FakeAuth(signedIn: false), orders: _FakeOrders()));
    expect(find.byKey(const ValueKey('ordersSignInPrompt')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('ordersSignInButton')),
        findsOneWidget);
  });

  testWidgets('user: own buyer orders only, tap opens escrow',
      (tester) async {
    final orders = _FakeOrders()
      ..buyer = [_order('mine')]
      ..agent = [_order('incoming')]
      ..all = [_order('everyone')];
    await _pump(tester, _wrap(_screen(), auth: _FakeAuth(), orders: orders));
    expect(find.byKey(const ValueKey('orderRow_mine')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderRow_incoming')), findsNothing);
    expect(find.byKey(const ValueKey('orderRow_everyone')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('orderRow_mine')));
    await tester.pumpAndSettle();
    expect(find.text(_l10n('chatEscrow')), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
  });

  testWidgets('agent: incoming + own-as-buyer merged, deduped',
      (tester) async {
    final shared = _order('shared', createdAt: DateTime.utc(2026, 12, 14));
    final orders = _FakeOrders()
      ..buyer = [shared, _order('bought', createdAt: DateTime.utc(2026, 12, 13))]
      ..agent = [shared, _order('incoming', createdAt: DateTime.utc(2026, 12, 12))];
    await _pump(
        tester,
        _wrap(_screen(),
            auth: _FakeAuth(role: 'agent'), orders: orders));
    expect(find.byKey(const ValueKey('orderRow_shared')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderRow_bought')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderRow_incoming')), findsOneWidget);
    // Newest first.
    final sharedTop =
        tester.getTopLeft(find.byKey(const ValueKey('orderRow_shared'))).dy;
    final boughtTop =
        tester.getTopLeft(find.byKey(const ValueKey('orderRow_bought'))).dy;
    expect(sharedTop, lessThan(boughtTop));
  });

  testWidgets('admin: all orders', (tester) async {
    final orders = _FakeOrders()
      ..all = [_order('one'), _order('two')];
    await _pump(
        tester,
        _wrap(_screen(),
            auth: _FakeAuth(role: 'admin', admin: true), orders: orders));
    expect(find.byKey(const ValueKey('orderRow_one')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderRow_two')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('orderRow_two')));
    await tester.pumpAndSettle();
    expect(find.text(_l10n('chatEscrow')), findsOneWidget);
  });

  testWidgets('empty list shows the no-orders state', (tester) async {
    await _pump(tester, _wrap(_screen(), auth: _FakeAuth(), orders: _FakeOrders()));
    expect(find.text(_l10n('noOrders')), findsOneWidget);
  });

  testWidgets('stream error surfaces, not a silent empty list',
      (tester) async {
    final orders = _FakeOrders()..error = Exception('permission-denied');
    await _pump(tester, _wrap(_screen(), auth: _FakeAuth(), orders: orders));
    expect(find.byKey(const ValueKey('ordersLoadError')), findsOneWidget);
    expect(find.text(_l10n('noOrders')), findsNothing);
  });

  testWidgets(
      'escrow: failed remote send restores text and shows error, '
      'no silent local bubble; chat load error is shown',
      (tester) async {
    await _pump(
        tester,
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: _FakeAuth()),
            Provider<ChatService>.value(value: _FailingChat()),
            ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
          ],
          child: MaterialApp(
            theme: TpTheme.light(),
            home: Scaffold(
              body: EscrowScreen(
                  l10n: _l10n, order: _order('o1'), orderId: 'o1'),
            ),
          ),
        ));
    // Chat stream error is visible in the card.
    expect(find.byKey(const ValueKey('chatLoadError')), findsOneWidget);

    final input = find.widgetWithText(TextField, _l10n('typeMessage'));
    await tester.enterText(input, 'hello agent');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    // Error snackbar, typed text restored in the input, and no
    // local bubble pretending it was delivered (the only
    // 'hello agent' is inside the TextField).
    expect(find.text(_l10n('somethingWentWrong')), findsWidgets);
    final field = tester.widget<TextField>(input);
    expect(field.controller!.text, 'hello agent');
    expect(find.text('hello agent'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
