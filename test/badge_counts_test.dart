import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/app_badge.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/main.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/chat_service.dart';
import 'package:trustpay/services/fcm_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

/// Red badge counts (Gary 2026-12-19): Orders tab + order
/// cards + app icon show UNREAD chat messages (entering a
/// chat clears its share); the bell shows unread foreground
/// notifications (cleared on list open or entering the
/// relevant order chat).
class _FakeAuth extends ChangeNotifier implements AuthService {
  @override
  User? get currentUser => null;
  @override
  String? get uid => 'agent-1';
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
  Stream<String> get roleStream => Stream.value('agent');
  @override
  String get currentRole => 'agent';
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
  List<Order> buyer = [];
  List<Order> agent = [];
  List<Order> all = [];
  @override
  Future<String> createOrder(Order order) async => 'order1';
  @override
  Stream<List<Order>> watchOrdersForBuyer(String uid) => Stream.value(buyer);
  @override
  Stream<List<Order>> watchOrdersForAgent(String uid) => Stream.value(agent);
  @override
  Stream<List<Order>> watchAllOrders() => Stream.value(all);
  @override
  Stream<Order?> watchOrder(String orderId) => Stream.value(null);
  @override
  Future<void> updateOrderStatus(String orderId, String status,
      {String? cancelReason}) async {}
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => '';
}

class _FakeChat extends ChatService {
  final Map<String, List<ChatMessage>> messages = {};
  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) =>
      Stream.value(messages[orderId] ?? const []);
}

ChatMessage _msg(String sender, int minute) => ChatMessage(
      'hi',
      false,
      '',
      senderId: sender,
      senderRole: 'buyer',
      createdAt: DateTime.utc(2026, 12, 19, 10, minute),
    );

Order _order(String id, String status) => Order(
  listing: Listing(
    id: 'l-$id',
    agentId: 'agent-1',
    agentName: 'Agent One',
    currency: 'THB',
    sellPrice: 620,
    buyPrice: 650,
    minAmount: 100,
    maxAmount: 100000,
    createdAt: DateTime.utc(2026, 12, 18),
  ),
  direction: 'buy',
  amount: 620,
  payMmk: 101000,
  id: id,
  buyerId: 'buyer-1',
  agentId: 'agent-1',
  status: status,
  createdAt: DateTime.utc(2026, 12, 19, 10),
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
  await load(
    'Noto Sans Myanmar',
    '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Regular.ttf',
  );
  await load(
    'Noto Sans Myanmar',
    '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Bold.ttf',
  );
  await load('MaterialIcons', '$m/MaterialIcons-Regular.otf');
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    // Freeze countdown 'now' at order creation: 30:00 stable.
    OrdersService.debugNow = DateTime.utc(2026, 12, 19, 10);
  });
  tearDownAll(() => OrdersService.debugNow = null);

  test('badge label caps at 99+', () {
    expect(formatBadgeCount(1), '1');
    expect(formatBadgeCount(99), '99');
    expect(formatBadgeCount(100), '99+');
    expect(formatBadgeCount(250), '99+');
  });

  testWidgets('badge pill hidden at 0, red with white count', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              TpCountBadge(count: 0),
              TpCountBadge(count: 2),
              TpCountBadge(count: 150),
            ],
          ),
        ),
      ),
    );
    expect(find.text('2'), findsOneWidget);
    expect(find.text('99+'), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  Future<({FcmService fcm, List<int> iconBadges})> pumpApp(
    WidgetTester tester, {
    bool myanmar = false,
    bool secondUnread = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final orders = _FakeOrders()
      ..agent = [_order('a', 'pending_agent'), _order('b', 'pending_payment')]
      ..buyer = [_order('c', 'completed')];
    // 2 unread from the buyer on order a; own + system
    // messages and the completed order never count.
    final chat = _FakeChat()
      ..messages['a'] = [
        _msg('buyer-1', 1),
        _msg('buyer-1', 2),
        _msg('agent-1', 3),
        const ChatMessage('sys', false, '', isSystem: true),
      ]
      ..messages['c'] = [_msg('buyer-1', 4)];
    if (secondUnread) chat.messages['b'] = [_msg('buyer-1', 5)];
    final iconBadges = <int>[];
    await tester.pumpWidget(
      TrustPayApp(
        initialMyanmar: myanmar,
        authService: _FakeAuth(),
        ordersService: orders,
        chatService: chat,
        notificationSoundPlayer: () {},
        appBadgeSetter: iconBadges.add,
      ),
    );
    await tester.pumpAndSettle();
    final fcm = Provider.of<FcmService>(
      tester.element(find.byType(MaterialApp)),
      listen: false,
    );
    return (fcm: fcm, iconBadges: iconBadges);
  }

  testWidgets('tab + card badge = unread messages, chat clears', (
    tester,
  ) async {
    final (:fcm, :iconBadges) = await pumpApp(tester);
    // 2 unread messages on order a (not 2 open orders).
    expect(find.byKey(const ValueKey('ordersTabBadge')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ordersTabBadge')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(iconBadges.last, 2);
    expect(fcm.unreadCount.value, 0);
    expect(find.byKey(const ValueKey('bellBadge')), findsNothing);
    // Order card shows its own 2; bell noti for order a = 1.
    fcm.recordMessage(const RemoteMessage(
      notification: RemoteNotification(title: 'Chat', body: 'hi'),
      data: {'url': '/#/escrow', 'orderId': 'a'},
    ));
    await tester.pump();
    expect(fcm.unreadCount.value, 1);
    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Countdown on BOTH expirable cards: pending_agent
    // (a) and already-confirmed pending_payment (b) alike.
    expect(find.byKey(const ValueKey('orderCountdown_a')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('orderCountdown_b')),
        findsOneWidget);
    expect(find.textContaining('Order expires in 30:00'),
        findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('orderUnreadBadge_a')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    // Enter the chat: card, tab, app icon and bell all clear.
    await tester.tap(find.byKey(const ValueKey('orderRow_a')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Countdown also at the top of the escrow card.
    expect(find.byKey(const ValueKey('orderCountdown')),
        findsOneWidget);
    expect(fcm.unreadCount.value, 0);
    expect(iconBadges.last, 0);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('orderUnreadBadge_a')), findsNothing);
    expect(find.byKey(const ValueKey('ordersTabBadge')), findsNothing);
    expect(find.byKey(const ValueKey('bellBadge')), findsNothing);
  });

  testWidgets('bell badge counts unread, list open does NOT clear', (tester) async {
    final (:fcm, iconBadges: _) = await pumpApp(tester);
    const msg = RemoteMessage(
      notification: RemoteNotification(
        title: 'New order',
        body: 'Confirm price',
      ),
      data: {'url': '/#/escrow'},
    );
    fcm.recordMessage(msg);
    fcm.recordMessage(msg);
    await tester.pump();
    expect(find.byKey(const ValueKey('bellBadge')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('bellBadge')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    // Dismiss the foreground banner, then open the list.
    await tester.pump(const Duration(seconds: 7));
    await tester.tap(find.byIcon(Icons.notifications_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Viewing the list clears nothing (Gary 2026-12-19):
    // only entering that order's chat reads it.
    expect(fcm.unreadCount.value, 2);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('bellBadge')), findsOneWidget);
  });

  testWidgets(
      'Orders tab entry clears nothing; chat entry clears '
      'only that order', (tester) async {
    final (:fcm, :iconBadges) =
        await pumpApp(tester, secondUnread: true);
    // a: 2 unread, b: 1 unread -> tab/icon 3.
    expect(iconBadges.last, 3);
    for (final id in ['a', 'b']) {
      fcm.recordMessage(RemoteMessage(
        notification:
            const RemoteNotification(title: 'Chat', body: 'hi'),
        data: {'url': '/#/escrow', 'orderId': id},
      ));
    }
    await tester.pump();
    expect(fcm.unreadCount.value, 2);
    await tester.pump(const Duration(seconds: 7));
    // Enter Orders tab: badges must persist.
    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('ordersTabBadge')),
            matching: find.text('3')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('orderUnreadBadge_a')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('orderUnreadBadge_b')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('bellBadge')), findsOneWidget);
    expect(fcm.unreadCount.value, 2);
    // Enter chat a only: a clears, b stays everywhere.
    await tester.tap(find.byKey(const ValueKey('orderRow_a')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(fcm.unreadCount.value, 1);
    expect(iconBadges.last, 1);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('orderUnreadBadge_a')),
        findsNothing);
    expect(find.byKey(const ValueKey('orderUnreadBadge_b')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('ordersTabBadge')),
            matching: find.text('1')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('bellBadge')), findsOneWidget);
  });

  testWidgets('Myanmar orders list 390: card badges (golden)', (tester) async {
    final (:fcm, iconBadges: _) = await pumpApp(tester, myanmar: true);
    const msg = RemoteMessage(
      notification: RemoteNotification(
        title: 'New order',
        body: 'Confirm price',
      ),
      data: {'url': '/#/escrow'},
    );
    fcm.recordMessage(msg);
    fcm.recordMessage(msg);
    fcm.recordMessage(msg);
    await tester.pump();
    // Let the banner auto-dismiss so the golden shows the
    // badges on the plain home screen.
    await tester.pump(const Duration(seconds: 7));
    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('ordersTabBadge')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderCountdown_a')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('bellBadge')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderUnreadBadge_a')), findsOneWidget);
    await expectLater(
      find.byType(TrustPayApp),
      matchesGoldenFile('goldens/badges_orders_my_390.png'),
    );
  });
}
