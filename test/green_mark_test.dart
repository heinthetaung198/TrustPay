import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/screens/profile_screen.dart';
import 'package:trustpay/services/auth_service.dart';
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

Order _order(String id, String agentId, int exchange,
        {String status = 'completed'}) =>
    Order(
      listing: Listing(
        id: 'l-$id',
        agentId: agentId,
        agentName: 'Agent $agentId',
        agentVerified: agentId == 'a1',
        currency: 'USD',
        sellPrice: 5430,
        buyPrice: 5330,
        minAmount: 10,
        maxAmount: 1000,
        createdAt: DateTime.utc(2026, 12, 20),
      ),
      direction: 'buy',
      amount: 20,
      id: id,
      buyerId: 'buyer',
      agentId: agentId,
      status: status,
      createdAt: DateTime.utc(2026, 12, 20),
      storedExchangeMmk: exchange,
      storedFeeMmk: (exchange * 0.01).round(),
      storedTotalMmk: exchange + (exchange * 0.01).round(),
    );

void main() {
  setUpAll(_loadFonts);

  test('verifiedFor: admin always, flag otherwise', () {
    expect(
        AuthService.verifiedFor(email: kAdminEmail, docVerified: null),
        isTrue);
    expect(
        AuthService.verifiedFor(email: 'a@b.c', docVerified: true), isTrue);
    expect(
        AuthService.verifiedFor(email: 'a@b.c', docVerified: false),
        isFalse);
    expect(
        AuthService.verifiedFor(email: 'a@b.c', docVerified: 'yes'),
        isFalse);
  });

  test('computeAgentFinance: volume/fee sorted desc, zero agents list',
      () {
    final rows = computeAgentFinance(
      [
        _order('1', 'a2', 50000),
        _order('2', 'a1', 100000),
        _order('3', 'a1', 200000),
        _order('4', 'a1', 999999, status: 'pending_agent'),
        _order('5', 'seller-x', 777777),
      ],
      {
        'a1': ('Aung Min', true),
        'a2': ('Su Su', false),
        'a3': ('Ko Ko', false),
      },
    );
    expect(rows.map((r) => r.uid).toList(), ['a1', 'a2', 'a3']);
    expect(rows[0].volumeMmk, 300000);
    expect(rows[0].feeMmk, 3000);
    expect(rows[0].verified, isTrue);
    expect(rows[2].volumeMmk, 0);
  });

  test('listing/order agentVerified round-trip, legacy defaults false',
      () {
    final l = Listing.fromMap({
      'agentId': 'a1',
      'agentName': 'Aung Min',
      'agentVerified': true,
      'currency': 'USD',
      'sellPrice': 5430,
      'buyPrice': 5330,
      'minAmount': 10,
      'maxAmount': 1000,
    }, docId: 'l1');
    expect(l.agentVerified, isTrue);
    final legacy = Listing.fromMap({
      'agentId': 'a1',
      'agentName': 'Aung Min',
      'currency': 'USD',
      'sellPrice': 5430,
      'buyPrice': 5330,
      'minAmount': 10,
      'maxAmount': 1000,
    }, docId: 'l2');
    expect(legacy.agentVerified, isFalse);
    final o = Order.fromMap({
      'listingId': 'l1',
      'agentId': 'a1',
      'agentName': 'Aung Min',
      'agentVerified': true,
      'currency': 'USD',
      'direction': 'buy',
      'price': 5430,
      'amount': 20,
      'status': 'completed',
    }, docId: 'o1');
    expect(o.listing.agentVerified, isTrue);
    expect(o.toMap()['agentVerified'], isTrue);
  });

  testWidgets('marketplace name green mark Myanmar 390 (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    const l10n = L10n(true);
    await tester.pumpWidget(MaterialApp(
      theme: TpTheme.light(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  CurrencyChip('USD'),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NameWithGreenMark(
                      name: 'Aung Min အမည်ရှည်ရှည် Agent',
                      verified: true,
                      l10n: l10n,
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight),
                    ),
                  ),
                  NewBadge(l10n),
                ]),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: NameWithGreenMark(
                  name: 'Su Su',
                  verified: false,
                  l10n: l10n,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight),
                ),
              ),
            ),
          ]),
        ),
      ),
    ));
    expect(find.byKey(const ValueKey('greenMark')), findsOneWidget);
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/green_mark_marketplace_my_390.png'));
  });

  testWidgets('admin panel green mark toggle Myanmar 390 (golden)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 320);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    const l10n = L10n(true);
    await tester.pumpWidget(MaterialApp(
      theme: TpTheme.light(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle(l10n('approvedAgents')),
              Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: TpColors.blueLight,
                    child:
                        Icon(Icons.person, size: 20, color: TpColors.blue),
                  ),
                  title: NameWithGreenMark(
                    name: 'Aung Min',
                    verified: true,
                    l10n: l10n,
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('agent@example.com',
                          style: TextStyle(
                              fontSize: 12,
                              color: TpColors.muted,
                              height: kMyLineHeight)),
                      GreenMarkToggle(
                          l10n: l10n, verified: true, onChanged: (_) {}),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ));
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/admin_green_mark_toggle_my_390.png'));
  });

  testWidgets('admin finance agents Myanmar 390 (golden) + toggle',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    const l10n = L10n(true);
    final toggles = <(String, bool)>[];
    await tester.pumpWidget(MaterialApp(
      theme: TpTheme.light(),
      home: Scaffold(
        body: ListView(children: [
          SectionTitle(l10n('agentsFinance')),
          AdminAgentsFinanceCard(
            l10n: l10n,
            rows: const [
              AgentFinance(
                  uid: 'a1',
                  name: 'Aung Min',
                  verified: true,
                  volumeMmk: 12500000,
                  feeMmk: 125000,
                  completedCount: 42),
              AgentFinance(
                  uid: 'a2',
                  name: 'Su Su',
                  verified: false,
                  volumeMmk: 3200000,
                  feeMmk: 32000,
                  completedCount: 11),
              AgentFinance(
                  uid: 'a3',
                  name: 'Ko Ko',
                  verified: false,
                  volumeMmk: 0,
                  feeMmk: 0,
                  completedCount: 0),
            ],
            busyUids: const {},
            onToggle: (uid, v) => toggles.add((uid, v)),
          ),
        ]),
      ),
    ));
    expect(find.byKey(const ValueKey('greenMark')), findsWidgets);
    expect(find.text('15,700,000 MMK'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('greenMarkSwitch')).at(1));
    expect(toggles, [('a2', true)]);
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/finance_agents_my_390.png'));
  });
}
