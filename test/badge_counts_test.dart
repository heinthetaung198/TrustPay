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

/// Red badge counts (Gary 2026-12-19): Orders tab shows the
/// role-scoped open-order count, the bell shows unread
/// foreground notifications (cleared on open), and the same
/// open count drives the installed-PWA app-icon badge.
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
  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) =>
      Stream.value(const []);
}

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
  createdAt: DateTime.utc(2026, 12, 18),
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
  });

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
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final orders = _FakeOrders()
      ..agent = [_order('a', 'pending_agent'), _order('b', 'pending_payment')]
      ..buyer = [_order('c', 'completed')];
    final iconBadges = <int>[];
    await tester.pumpWidget(
      TrustPayApp(
        initialMyanmar: myanmar,
        authService: _FakeAuth(),
        ordersService: orders,
        chatService: _FakeChat(),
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

  testWidgets('Orders tab badge = role-scoped open count, app icon set', (
    tester,
  ) async {
    final (:fcm, :iconBadges) = await pumpApp(tester);
    // 2 open incoming (pending_agent + pending_payment); the
    // completed buyer order does not count.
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
  });

  testWidgets('bell badge counts unread, clears on open', (tester) async {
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
    await tester.pumpAndSettle();
    expect(fcm.unreadCount.value, 0);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bellBadge')), findsNothing);
  });

  testWidgets('Myanmar home 390: tab + bell badges (golden)', (tester) async {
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
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ordersTabBadge')), findsOneWidget);
    expect(find.byKey(const ValueKey('bellBadge')), findsOneWidget);
    await expectLater(
      find.byType(TrustPayApp),
      matchesGoldenFile('goldens/badges_home_my_390.png'),
    );
  });
}
