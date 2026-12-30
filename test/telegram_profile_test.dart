import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/screens/profile_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/telegram_service.dart';
import 'package:trustpay/widgets.dart';

/// Real fonts once in setUpAll (same pattern as
/// profile_menu_test.dart; FontLoader inside testWidgets
/// hangs on this VM).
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

class _FakeAuthService extends ChangeNotifier implements AuthService {
  @override
  User? get currentUser => null;
  @override
  String? get uid => 'test-uid';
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
  Stream<String> get roleStream => Stream.value('user');
  @override
  String get currentRole => 'user';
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

class _FakeTelegramService implements TelegramService {
  _FakeTelegramService(this.link);
  TelegramLink? link;
  int createCalls = 0;
  int disconnectCalls = 0;

  @override
  Stream<TelegramLink?> watchLink(String uid) => Stream.value(link);

  @override
  Future<String> createLinkCode(String uid) async {
    createCalls++;
    return 'TestCode1234567890abcd';
  }

  @override
  Future<void> disconnect(String uid) async {
    disconnectCalls++;
  }

  @override
  String connectUrl(String code) =>
      'https://t.me/$kTelegramBotUsername?start=$code';
}

const _l10n = L10n(false);
const _l10nMy = L10n(true);

Future<void> _pump390(
    WidgetTester tester, L10n l10n, _FakeTelegramService telegram) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(value: _FakeAuthService()),
      Provider<TelegramService>.value(value: telegram),
    ],
    child: MaterialApp(
      theme: TpTheme.light(),
      home: Scaffold(
        body: ProfileScreen(
            l10n: l10n, onOpenOrders: () {}, onLanguageChanged: (_) {}),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  for (final l10n in [_l10n, _l10nMy]) {
    testWidgets(
        'not connected: Connect creates a code (${l10n.my ? 'My' : 'EN'} 390px)',
        (tester) async {
      final telegram = _FakeTelegramService(null);
      await _pump390(tester, l10n, telegram);
      expect(find.byKey(const ValueKey('telegramCard')), findsOneWidget);
      expect(find.text(l10n('telegramTitle')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('telegramConnectButton')));
      await tester.pumpAndSettle();
      expect(telegram.createCalls, 1);
      expect(find.text(l10n('telegramOpenHint')), findsOneWidget);
        });
  }

  for (final l10n in [_l10n, _l10nMy]) {
    testWidgets(
        'connected: username + Disconnect (${l10n.my ? 'My' : 'EN'} 390px)',
        (tester) async {
      final telegram =
          _FakeTelegramService(const TelegramLink(username: 'gary_mm'));
      await _pump390(tester, l10n, telegram);
      expect(find.text(l10n('telegramConnected')), findsOneWidget);
      expect(find.text('@gary_mm'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester
          .tap(find.byKey(const ValueKey('telegramDisconnectButton')));
      await tester.pumpAndSettle();
      expect(telegram.disconnectCalls, 1);
        });
  }

  test('connect url carries the one-time code', () {
    final telegram = _FakeTelegramService(null);
    expect(
      telegram.connectUrl('abc123'),
      'https://t.me/$kTelegramBotUsername?start=abc123',
    );
  });
}
