// Admin queues (re-audit 2026-12-20): reports + orderFlags
// were write-only. Models tolerate legacy docs; panel shows
// open queues with resolve/acknowledge, empty/error states,
// tap-to-open-order, admin-only. Golden Myanmar 390.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/language_scope.dart';
import 'package:trustpay/screens/admin_panel_screen.dart';
import 'package:trustpay/services/admin_queues_service.dart';
import 'package:trustpay/services/applications_service.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

import 'agent_ui_test.dart'
    show FakeApplicationsService, FakeAuthService, FakeOrdersService;

class _FakeQueues implements AdminQueuesService {
  List<ListingReport> reports = [];
  List<OrderFlag> flags = [];
  Object? reportsError;
  Object? flagsError;
  final List<(String, String)> resolved = [];
  final List<(String, String)> acknowledged = [];

  @override
  Stream<List<ListingReport>> watchReports() => reportsError != null
      ? Stream.error(reportsError!)
      : Stream.value(reports);

  @override
  Stream<List<OrderFlag>> watchOrderFlags() => flagsError != null
      ? Stream.error(flagsError!)
      : Stream.value(flags);

  @override
  Future<void> markReportResolved(String reportId,
      {required String adminUid}) async {
    resolved.add((reportId, adminUid));
    reports = reports
        .map((r) => r.id == reportId
            ? ListingReport(
                id: r.id,
                listingId: r.listingId,
                reporterId: r.reporterId,
                reason: r.reason,
                createdAt: r.createdAt,
                status: 'resolved',
                resolvedBy: adminUid,
              )
            : r)
        .toList();
  }

  @override
  Future<void> acknowledgeOrderFlag(String flagId,
      {required String adminUid}) async {
    acknowledged.add((flagId, adminUid));
  }
}

class _FlagOrders extends FakeOrdersService {
  Order? flagged;
  @override
  Stream<Order?> watchOrder(String orderId) => Stream.value(flagged);
}

Order _accountOrder() => Order(
      listing: Listing(
        id: 'acc1',
        agentId: 'seller1',
        agentName: 'Ko Zaw',
        currency: 'MMK',
        sellPrice: 150000,
        buyPrice: 150000,
        minAmount: 0,
        maxAmount: 150000,
        createdAt: DateTime(2026, 12, 19),
      ),
      direction: 'buy',
      amount: 150000,
      id: 'ord-flag-1',
      buyerId: 'buyer1',
      agentId: 'seller1',
      status: 'paid',
      createdAt: DateTime.now(),
      type: 'account',
      title: 'MLBB account',
      category: 'game',
      platform: 'Mobile Legends',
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

  group('queue models tolerate legacy docs', () {
    test('report without status is open; resolved parses', () {
      final legacy = ListingReport.fromMap({
        'listingId': 'acc1',
        'reporterId': 'u1',
        'reason': 'scam',
      }, docId: 'r1');
      expect(legacy.isOpen, isTrue);
      expect(legacy.status, 'open');
      final done = ListingReport.fromMap({
        'listingId': 'acc1',
        'reporterId': 'u1',
        'status': 'resolved',
        'resolvedBy': 'admin1',
      }, docId: 'r2');
      expect(done.isOpen, isFalse);
      expect(done.resolvedBy, 'admin1');
    });

    test('flag reason shapes: list, string, alternate keys', () {
      expect(
          OrderFlag.fromMap({
            'orderId': 'o1',
            'reasons': ['price mismatch', ''],
          }, docId: 'f1')
              .reasons,
          ['price mismatch']);
      expect(
          OrderFlag.fromMap({'orderId': 'o1', 'reason': 'total off'},
                  docId: 'f2')
              .reasons,
          ['total off']);
      final legacy = OrderFlag.fromMap({'orderId': 'o1'}, docId: 'f3');
      expect(legacy.isOpen, isTrue);
      expect(legacy.reasons, isEmpty);
      expect(
          OrderFlag.fromMap(
                  {'orderId': 'o1', 'acknowledged': true},
                  docId: 'f4')
              .isOpen,
          isFalse);
    });
  });

  Widget wrap(_FakeQueues queues,
      {bool admin = true, _FlagOrders? orders, bool myanmar = true}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthService>.value(
            value: FakeAuthService(
                signedIn: true,
                uidValue: admin ? 'admin1' : 'user1',
                admin: admin,
                role: admin ? 'admin' : 'user')),
        Provider<ApplicationsService>.value(
            value: FakeApplicationsService()),
        Provider<OrdersService>.value(value: orders ?? _FlagOrders()),
        Provider<AdminQueuesService>.value(value: queues),
      ],
      child: MaterialApp(
        theme: TpTheme.light(),
        builder: (context, child) =>
            LanguageScope(myanmar: myanmar, child: child!),
        home: Scaffold(
          body: AdminPanelScreen(
            l10n: L10n(myanmar),
            myanmar: myanmar,
            onLanguageChanged: (_) {},
          ),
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

  _FakeQueues seeded() => _FakeQueues()
    ..reports = [
      ListingReport(
        id: 'r1',
        listingId: 'acc-123',
        reporterId: 'buyer-9',
        reason: 'Fake screenshot, stolen account',
        createdAt: DateTime(2026, 12, 20, 9, 30),
      ),
      ListingReport(
        id: 'r2',
        listingId: 'acc-999',
        reporterId: 'buyer-2',
        status: 'resolved',
        createdAt: DateTime(2026, 12, 19),
      ),
    ]
    ..flags = [
      OrderFlag(
        id: 'f1',
        orderId: 'ord-flag-1',
        reasons: const ['exchangeMmk mismatch', 'fee mismatch'],
        createdAt: DateTime(2026, 12, 20, 10, 5),
      ),
      const OrderFlag(id: 'f2', orderId: 'ord-old', acknowledged: true),
    ];

  testWidgets('queues render open items only, Myanmar 390 golden',
      (tester) async {
    final queues = seeded();
    await pump(tester, wrap(queues));
    expect(find.byKey(const ValueKey('report_r1')), findsOneWidget);
    expect(find.byKey(const ValueKey('report_r2')), findsNothing);
    expect(find.byKey(const ValueKey('orderFlag_f1')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderFlag_f2')), findsNothing);
    expect(find.textContaining('acc-123'), findsOneWidget);
    expect(find.textContaining('Fake screenshot'), findsOneWidget);
    expect(find.textContaining('buyer-9'), findsOneWidget);
    expect(find.textContaining('exchangeMmk mismatch'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/admin_queues_my_390.png'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('resolve + acknowledge call the service as admin',
      (tester) async {
    final queues = seeded();
    await pump(tester, wrap(queues));
    await tester.ensureVisible(
        find.byKey(const ValueKey('reportResolve_r1')));
    await tester.tap(find.byKey(const ValueKey('reportResolve_r1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(queues.resolved, [('r1', 'admin1')]);
    await tester.ensureVisible(find.byKey(const ValueKey('flagAck_f1')));
    await tester.tap(find.byKey(const ValueKey('flagAck_f1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(queues.acknowledged, [('f1', 'admin1')]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tap flag opens the order escrow chat', (tester) async {
    final queues = seeded();
    final orders = _FlagOrders()..flagged = _accountOrder();
    await pump(tester, wrap(queues, orders: orders));
    await tester
        .ensureVisible(find.byKey(const ValueKey('orderFlagOpen_f1')));
    await tester.tap(find.byKey(const ValueKey('orderFlagOpen_f1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('MLBB account'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty and error states are visible', (tester) async {
    await pump(tester, wrap(_FakeQueues()));
    expect(find.byKey(const ValueKey('noReports')), findsOneWidget);
    expect(find.byKey(const ValueKey('noOrderFlags')), findsOneWidget);
    final broken = _FakeQueues()
      ..reportsError = StateError('denied')
      ..flagsError = StateError('denied');
    await pump(tester, wrap(broken));
    expect(find.byKey(const ValueKey('reportsError')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderFlagsError')), findsOneWidget);
  });

  testWidgets('non-admin sees no queues (access denied)',
      (tester) async {
    await pump(tester, wrap(seeded(), admin: false));
    expect(find.byKey(const ValueKey('report_r1')), findsNothing);
    expect(find.byKey(const ValueKey('orderFlag_f1')), findsNothing);
    expect(find.text('ဝင်ခွင့် မရှိပါ'), findsOneWidget);
  });

  testWidgets('queues render in English too', (tester) async {
    await pump(tester, wrap(seeded(), myanmar: false));
    expect(find.text('Listing reports'), findsOneWidget);
    expect(find.text('Order flags'), findsOneWidget);
    expect(find.text('Mark resolved'), findsOneWidget);
    expect(find.text('Acknowledge'), findsOneWidget);
  });
}
