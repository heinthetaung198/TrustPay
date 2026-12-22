// Admin (no Gary) + red ADMIN mark chat bubble (2026-12-22).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/escrow_screen.dart';
import 'package:trustpay/services/chat_service.dart';
import 'package:trustpay/services/orders_service.dart';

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

class _Chat extends ChatService {
  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) => Stream.value([
        ChatMessage('ငွေ ပို့ပြီးပါပြီ', false, '10:01',
            senderId: 'buyer1', senderRole: 'buyer', senderName: 'Aung'),
        ChatMessage('KPay နံပါတ် ဒီမှာ ပို့ပေးပါမယ်။ ငွေရရင် အတည်ပြုပေးပါမယ်။',
            false, '10:02',
            senderId: 'admin1', senderRole: 'admin', senderName: 'Admin'),
        ChatMessage('ဟုတ်ကဲ့ ပို့ပေးပါမယ်', false, '10:03',
            senderId: 'agent1', senderRole: 'agent', senderName: 'Test Agent'),
      ]);
  @override
  Future<void> sendMessage(String orderId,
      {required String senderId,
      required String senderRole,
      required String senderName,
      required String text}) async {}
}

class _Orders implements OrdersService {
  @override
  Future<String> createOrder(Order order) async => 'order1';
  @override
  Stream<List<Order>> watchOrdersForBuyer(String uid) => Stream.value(const []);
  @override
  Stream<List<Order>> watchOrdersForAgent(String uid) => Stream.value(const []);
  @override
  Stream<List<Order>> watchAllOrders() => Stream.value(const []);
  @override
  Stream<Order?> watchOrder(String orderId) => Stream.value(null);
  @override
  Future<void> updateOrderStatus(String orderId, String status,
      {String? cancelReason}) async {}
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => 'sent';
}

void main() {
  setUpAll(_loadFonts);

  test('no Gary in app UI strings', () {
    final src = File('lib/l10n.dart').readAsStringSync();
    expect(src.contains('Admin Gary'), isFalse);
    expect(const L10n(false)('adminLabel'), 'Admin');
    expect(const L10n(true)('adminLabel'), 'Admin');
  });

  testWidgets('admin bubble red mark Myanmar 390px (golden)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final listing = Listing(
      id: 'l1',
      agentId: 'agent1',
      agentName: 'Test Agent',
      currency: 'USD',
      sellPrice: 5359,
      buyPrice: 5253,
      minAmount: 10,
      maxAmount: 1000,
      createdAt: DateTime(2026, 12, 22),
    );
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
        Provider<OrdersService>.value(value: _Orders()),
        Provider<ChatService>.value(value: _Chat()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: EscrowScreen(
            l10n: const L10n(true),
            order: Order(listing: listing, direction: 'buy', amount: 10, payMmk: 54126),
            orderId: 'order1',
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('adminRedMark')), findsOneWidget);
    expect(find.text('ADMIN'), findsOneWidget);
    expect(find.text('Admin Gary'), findsNothing);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/admin_red_mark_my_390.png'),
    );
  });
}
