import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/language_scope.dart';
import 'package:trustpay/rates.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/escrow_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

import 'agent_ui_test.dart' show FakeAuthService, FakeOrdersService;

/// Gary 2026-12-19: (1) language switch inside escrow chat
/// must not exit the chat, (2) 30-minute agent-confirm
/// countdown + auto-cancel, (3) chat bell is a real ping.

const _thb = CurrencyRate(code: 'THB', buy: 157.59, sell: 159.56, decimals: 2);

RatesStore _rates() => RatesStore(
      initialRates: LiveRates(
        updatedAt: DateTime.now(),
        rates: const [_thb],
        isLive: true,
      ),
    );

Listing _listing() => Listing(
      id: 'l1',
      agentId: 'agent1',
      agentName: 'Test Agent',
      currency: 'THB',
      sellPrice: 620,
      buyPrice: 650,
      minAmount: 100,
      maxAmount: 100000,
      createdAt: DateTime(2026, 12, 19),
    );

Order _order({DateTime? createdAt, String status = 'pending_agent'}) =>
    Order(
      listing: _listing(),
      direction: 'buy',
      amount: 620,
      payMmk: 101000,
      id: 'order1',
      buyerId: 'buyer1',
      agentId: 'agent1',
      status: status,
      createdAt: createdAt,
    );

class _RecordingOrders extends FakeOrdersService {
  final List<(String, String, String?)> updates = [];
  final List<String> pings = [];
  String pingResult = 'sent';
  bool pingThrows = false;
  @override
  Future<void> updateOrderStatus(String orderId, String status,
      {String? cancelReason}) async {
    updates.add((orderId, status, cancelReason));
  }

  @override
  Future<bool> expireOrderIfNeeded(Order order) async {
    if (order.status != 'pending_agent' ||
        !OrdersService.isConfirmWindowExpired(order.createdAt)) {
      return false;
    }
    await updateOrderStatus(order.id, 'cancelled',
        cancelReason: 'expired');
    return true;
  }

  @override
  Future<String> sendPing(String orderId) async {
    if (pingThrows) throw StateError('boom');
    pings.add(orderId);
    return pingResult;
  }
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

void main() {
  setUpAll(_loadFonts);

  group('30-minute confirm window', () {
    test('deadline, remaining, expiry', () {
      final created = DateTime(2026, 12, 19, 1, 0);
      expect(OrdersService.confirmDeadline(created),
          DateTime(2026, 12, 19, 1, 30));
      expect(
          OrdersService.confirmRemaining(created,
              now: DateTime(2026, 12, 19, 1, 10)),
          const Duration(minutes: 20));
      expect(
          OrdersService.isConfirmWindowExpired(created,
              now: DateTime(2026, 12, 19, 1, 29, 59)),
          isFalse);
      expect(
          OrdersService.isConfirmWindowExpired(created,
              now: DateTime(2026, 12, 19, 1, 30)),
          isTrue);
      expect(OrdersService.isConfirmWindowExpired(null), isFalse);
      expect(OrdersService.confirmRemaining(null), isNull);
    });

    test('expiry cancel transition: participants/admin only, '
        'only when expired', () {
      bool can(String uid,
              {bool admin = false, bool expired = true}) =>
          OrdersService.canTransition(
            from: 'pending_agent',
            to: 'cancelled',
            uid: uid,
            buyerId: 'buyer1',
            agentId: 'agent1',
            isAdmin: admin,
            confirmWindowExpired: expired,
          );
      expect(can('buyer1'), isTrue);
      expect(can('agent1'), isTrue);
      expect(can('x', admin: true), isTrue);
      expect(can('stranger'), isFalse);
      // Not expired: buyer/admin still cannot cancel pending.
      expect(can('buyer1', expired: false), isFalse);
      expect(can('x', admin: true, expired: false), isFalse);
    });
  });

  Widget wrap({
    required ValueNotifier<bool> myanmar,
    required _RecordingOrders orders,
    Order? order,
    String uid = 'buyer1',
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthService>.value(
            value: FakeAuthService(signedIn: true, uidValue: uid)),
        Provider<OrdersService>.value(value: orders),
        ChangeNotifierProvider<RatesStore>.value(value: _rates()),
      ],
      child: MaterialApp(
        theme: TpTheme.light(),
        builder: (context, child) => ValueListenableBuilder<bool>(
          valueListenable: myanmar,
          builder: (_, my, __) =>
              LanguageScope(myanmar: my, child: child!),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                key: const ValueKey('openChat'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PushedEscrowScreen(
                      l10n: const L10n(true),
                      order: order ?? _order(createdAt: DateTime.now()),
                      orderId: 'order1',
                      myanmar: true,
                      onLanguageChanged: (v) => myanmar.value = v,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
      'language switch inside chat stays in chat, text switches, '
      'countdown shows (Myanmar 390 golden)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final myanmar = ValueNotifier<bool>(true);
    final orders = _RecordingOrders();
    await tester.pumpWidget(wrap(myanmar: myanmar, orders: orders));
    await tester.tap(find.byKey(const ValueKey('openChat')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // In chat, Myanmar, countdown visible ~30:00.
    expect(find.byKey(const ValueKey('confirmCountdown')),
        findsOneWidget);
    expect(find.textContaining('ကျန်ချိန်'), findsOneWidget);
    expect(find.textContaining('29:'), findsWidgets);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escrow_countdown_my_390.png'),
    );
    // Tap language toggle (မြန်မာ -> EN): must NOT pop the chat.
    await tester.tap(find.text('မြန်မာ'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('confirmCountdown')),
        findsOneWidget);
    expect(find.textContaining('Agent must confirm within'),
        findsOneWidget);
    expect(find.text('EN'), findsOneWidget);
    // Back still returns home (route stack intact).
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('openChat')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expired pending order auto-cancels on chat open',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final orders = _RecordingOrders();
    await tester.pumpWidget(wrap(
      myanmar: ValueNotifier<bool>(true),
      orders: orders,
      order: _order(
          createdAt:
              DateTime.now().subtract(const Duration(minutes: 31))),
    ));
    await tester.tap(find.byKey(const ValueKey('openChat')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(orders.updates, [('order1', 'cancelled', 'expired')]);
    expect(find.text(const L10n(true)('statusCancelled')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('confirmCountdown')),
        findsNothing);
  });

  testWidgets('bell ping: sent, cooldown and failure are honest',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final orders = _RecordingOrders();
    await tester.pumpWidget(wrap(
        myanmar: ValueNotifier<bool>(false), orders: orders));
    await tester.tap(find.byKey(const ValueKey('openChat')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byKey(const ValueKey('notiButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(orders.pings, ['order1']);
    expect(find.text(const L10n(false)('notiSent')), findsOneWidget);

    ScaffoldMessenger.of(tester.element(find.byKey(const ValueKey('notiButton')))).clearSnackBars();
    await tester.pump(const Duration(milliseconds: 400));
    orders.pingResult = 'cooldown';
    await tester.tap(find.byKey(const ValueKey('notiButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(const L10n(false)('pingCooldown')),
        findsOneWidget);

    ScaffoldMessenger.of(tester.element(find.byKey(const ValueKey('notiButton')))).clearSnackBars();
    await tester.pump(const Duration(milliseconds: 400));
    orders.pingThrows = true;
    await tester.tap(find.byKey(const ValueKey('notiButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('could not be sent'), findsOneWidget);
  });
}
