import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/main.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/chat_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

/// Gary 2026-12-19: inside Profile sub-screens language could
/// not switch (only the AppBar pill changed — bodies kept the
/// snapshot L10n captured at push time), an error card showed
/// and Settings/menu disappeared. Every pushed screen must
/// read the live LanguageScope and rebuild in place; the
/// Profile menu must still be there after Back.
class _FakeAdminAuth extends ChangeNotifier implements AuthService {
  @override
  User? get currentUser => null;
  @override
  String? get uid => 'admin-1';
  @override
  Stream<User?> get authStateChanges => Stream.value(null);
  @override
  Future<void> signInWithGoogle() async {}
  @override
  Future<void> signOut() async {}
  @override
  bool get isSignedIn => true;
  @override
  bool get isAdmin => true;
  @override
  Stream<String> get roleStream => Stream.value('admin');
  @override
  String get currentRole => 'admin';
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

const _en = L10n(false);
const _my = L10n(true);

Future<void> _pumpApp(WidgetTester tester, {bool myanmar = false}) async {
  tester.view.physicalSize = const Size(390, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(TrustPayApp(
    initialMyanmar: myanmar,
    authService: _FakeAdminAuth(),
    ordersService: _FakeOrders(),
    chatService: _FakeChat(),
    notificationSoundPlayer: () {},
    appBadgeSetter: (_) {},
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_en('profile')));
  await tester.pumpAndSettle();
  expect(find.byType(TpErrorCard), findsNothing);
  expect(find.text(_en('settings')), findsOneWidget);
}

/// Toggle EN -> Myanmar via the AppBar pill, assert the body
/// switched in place (no exit, no error card), then Back and
/// assert the Profile menu is intact in Myanmar.
Future<void> _toggleAndBack(
    WidgetTester tester, String bodyKeyMy) async {
  await tester.tap(find.text('EN'));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  expect(find.byType(TpErrorCard), findsNothing);
  expect(find.text(_my(bodyKeyMy)), findsWidgets);
  expect(find.text('မြန်မာ'), findsOneWidget);
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
  expect(find.byType(TpErrorCard), findsNothing);
  expect(find.text(_my('settings')), findsOneWidget);
  expect(find.text(_my('help')), findsOneWidget);
  expect(find.text(_my('wallet')), findsOneWidget);
}

void main() {
  setUpAll(_loadFonts);

  for (final (menuKey, bodyKey) in [
    ('boostListing', 'whatIsBoost'),
    ('wallet', 'walletNoBalance'),
    ('help', 'howEscrowWorks'),
    ('adminPanel', 'openOrders'),
  ]) {
    testWidgets('Profile > $menuKey switches language in place',
        (tester) async {
      await _pumpApp(tester);
      await tester.tap(find.text(_en(menuKey)));
      await tester.pumpAndSettle();
      expect(find.byType(TpErrorCard), findsNothing);
      expect(find.text(_en(bodyKey)), findsWidgets);
      await _toggleAndBack(tester, bodyKey);
    });
  }

  testWidgets('Profile > Settings switches language in place',
      (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text(_en('settings')));
    await tester.pumpAndSettle();
    expect(find.byType(TpErrorCard), findsNothing);
    await tester.tap(find.byKey(const ValueKey('languageMyanmarOption')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TpErrorCard), findsNothing);
    // Still on Settings, now in Myanmar — content did not vanish.
    expect(find.text(_my('settings')), findsWidgets);
    expect(find.text(_my('language')), findsOneWidget);
    expect(find.text(_my('notifications')), findsWidgets);
    expect(find.text(_my('about')), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(TpErrorCard), findsNothing);
    expect(find.text(_my('settings')), findsOneWidget);
  });

  testWidgets('Notifications switches language in place', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byIcon(Icons.notifications_outlined).first);
    await tester.pumpAndSettle();
    expect(find.text(_en('notifications')), findsWidgets);
    await _toggleAndBack(tester, 'notifications');
  });

  testWidgets('Settings golden Myanmar 390', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(TrustPayApp(
      initialMyanmar: true,
      authService: _FakeAdminAuth(),
      ordersService: _FakeOrders(),
      chatService: _FakeChat(),
      notificationSoundPlayer: () {},
      appBadgeSetter: (_) {},
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_my('profile')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(_my('settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_my('settings')));
    await tester.pumpAndSettle();
    expect(find.byType(TpErrorCard), findsNothing);
    expect(find.text(_my('language')), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/settings_live_my_390.png'),
    );
  });

  testWidgets('Settings golden English 390', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(TrustPayApp(
      authService: _FakeAdminAuth(),
      ordersService: _FakeOrders(),
      chatService: _FakeChat(),
      notificationSoundPlayer: () {},
      appBadgeSetter: (_) {},
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en('profile')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(_en('settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en('settings')));
    await tester.pumpAndSettle();
    expect(find.byType(TpErrorCard), findsNothing);
    expect(find.text(_en('language')), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/settings_live_en_390.png'),
    );
  });
}
