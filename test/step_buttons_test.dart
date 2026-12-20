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

/// Gary 2026-12-19 step buttons: buyer 'ငွေလွှဲပြီးပြီ' ->
/// admin 'ငွေရပြီ' -> agent/seller 'ပို့ပြီးပြီ'/'အကောင့်
/// လွှဲပြီးပြီ' -> buyer 'ရပြီ'. Only the exact party sees
/// each; expiry only pending_agent/pending_payment.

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
            CurrencyRate(code: 'THB', buy: 157.59, sell: 159.56, decimals: 2)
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

  Future<void> pump(WidgetTester tester, Widget w) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(w);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  // (status, uid, admin, buttonKey or null, label)
  final cases = <(String, String, bool, String?, String)>[
    ('pending_payment', 'buyer1', false, 'stepPaidButton', 'ငွေလွှဲပြီးပြီ'),
    ('pending_payment', 'agent1', false, null, ''),
    ('pending_payment', 'admin1', true, null, ''),
    ('paid', 'admin1', true, 'stepPaymentReceivedButton', 'ငွေရပြီ'),
    ('paid', 'buyer1', false, null, ''),
    ('paid', 'agent1', false, null, ''),
    ('confirmed', 'agent1', false, 'stepSentButton', 'ပို့ပြီးပြီ'),
    ('confirmed', 'buyer1', false, null, ''),
    ('confirmed', 'admin1', true, null, ''),
    ('agent_sent', 'buyer1', false, 'stepReceivedButton', 'ရပြီ'),
    ('agent_sent', 'agent1', false, null, ''),
    ('agent_sent', 'admin1', true, null, ''),
  ];
  for (final (status, uid, admin, key, label) in cases) {
    testWidgets('step visibility $status as $uid admin=$admin',
        (tester) async {
      final orders = _RecordingOrders();
      await pump(tester,
          wrap(orders, _order(status), uid: uid, admin: admin));
      if (key == null) {
        for (final k in [
          'stepPaidButton',
          'stepPaymentReceivedButton',
          'stepSentButton',
          'stepReceivedButton',
        ]) {
          expect(find.byKey(ValueKey(k)), findsNothing, reason: k);
        }
      } else {
        expect(find.byKey(ValueKey(key)), findsOneWidget);
        expect(find.text(label), findsWidgets);
      }
      // Admin Close remains for admin in every open status.
      if (admin) {
        expect(find.byKey(const ValueKey('closeOrderButton')),
            findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('account seller sees handed-over label', (tester) async {
    final orders = _RecordingOrders();
    await pump(
        tester,
        wrap(orders, _order('confirmed', type: 'account'),
            uid: 'agent1'));
    expect(find.byKey(const ValueKey('stepSentButton')),
        findsOneWidget);
    expect(find.text('အကောင့် လွှဲပြီးပြီ'), findsOneWidget);
  });

  testWidgets(
      'buyer paid: confirm dialog, transition, system line, '
      'countdown gone, golden Myanmar 390', (tester) async {
    final orders = _RecordingOrders();
    await pump(tester,
        wrap(orders, _order('pending_payment'), uid: 'buyer1'));
    expect(find.byKey(const ValueKey('orderCountdown')),
        findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escrow_step_paid_my_390.png'),
    );
    await tester.tap(find.byKey(const ValueKey('stepPaidButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Cancel first: nothing happens.
    await tester.tap(find.byKey(const ValueKey('stepCancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(orders.updates, isEmpty);
    // Confirm: paid, system line, no countdown, note shows.
    await tester.tap(find.byKey(const ValueKey('stepPaidButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('stepConfirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(orders.updates, [('order1', 'paid')]);
    expect(find.textContaining('ဝယ်သူ ငွေလွှဲပြီးပါပြီ'),
        findsWidgets);
    expect(find.byKey(const ValueKey('orderCountdown')),
        findsNothing);
    expect(find.byKey(const ValueKey('orderNoAutoCancel')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('stepPaidButton')),
        findsNothing);
  });

  testWidgets('dispute: participant raises from paid, dialog first (M9)',
      (tester) async {
    final orders = _RecordingOrders();
    await pump(tester, wrap(orders, _order('paid'), uid: 'buyer1'));
    expect(find.byKey(const ValueKey('disputeButton')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('disputeButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Cancel: nothing happens.
    await tester.tap(find.byKey(const ValueKey('disputeCancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(orders.updates, isEmpty);
    // Confirm: disputed, button gone, no-auto-cancel note stays.
    await tester.tap(find.byKey(const ValueKey('disputeButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('disputeConfirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(orders.updates, [('order1', 'disputed')]);
    expect(find.byKey(const ValueKey('disputeButton')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dispute: non-participant and disputed/final see none',
      (tester) async {
    final orders = _RecordingOrders();
    await pump(tester, wrap(orders, _order('paid'), uid: 'stranger'));
    expect(find.byKey(const ValueKey('disputeButton')), findsNothing);
    await pump(tester, wrap(orders, _order('disputed'), uid: 'buyer1'));
    expect(find.byKey(const ValueKey('disputeButton')), findsNothing);
    await pump(
        tester, wrap(orders, _order('completed'), uid: 'agent1'));
    expect(find.byKey(const ValueKey('disputeButton')), findsNothing);
    // Agent participant after payment does see it.
    await pump(
        tester, wrap(orders, _order('confirmed'), uid: 'agent1'));
    expect(find.byKey(const ValueKey('disputeButton')), findsOneWidget);
    // Re-audit freeze fix: NO dispute before payment, for any
    // party (buyer/agent/admin) — reject/cancel/expiry instead.
    for (final status in ['pending_agent', 'pending_payment']) {
      for (final (uid, admin) in [
        ('buyer1', false),
        ('agent1', false),
        ('admin1', true),
      ]) {
        await pump(tester,
            wrap(orders, _order(status), uid: uid, admin: admin));
        expect(find.byKey(const ValueKey('disputeButton')),
            findsNothing,
            reason: '$status as $uid');
      }
    }
    expect(tester.takeException(), isNull);
  });

  test('canTransition actor matrix for steps', () {
    bool can(String from, String to, String uid,
            {bool admin = false}) =>
        OrdersService.canTransition(
          from: from,
          to: to,
          uid: uid,
          buyerId: 'buyer1',
          agentId: 'agent1',
          isAdmin: admin,
        );
    expect(can('pending_payment', 'paid', 'buyer1'), isTrue);
    expect(can('pending_payment', 'paid', 'agent1'), isFalse);
    expect(can('pending_payment', 'paid', 'admin1', admin: true),
        isFalse);
    expect(can('paid', 'confirmed', 'admin1', admin: true), isTrue);
    expect(can('paid', 'confirmed', 'buyer1'), isFalse);
    expect(can('paid', 'confirmed', 'agent1'), isFalse);
    expect(can('confirmed', 'agent_sent', 'agent1'), isTrue);
    expect(can('confirmed', 'agent_sent', 'buyer1'), isFalse);
    expect(
        can('confirmed', 'agent_sent', 'admin1', admin: true),
        isFalse);
    expect(can('agent_sent', 'completed', 'buyer1'), isTrue);
    expect(can('agent_sent', 'completed', 'agent1'), isFalse);
  });
}
