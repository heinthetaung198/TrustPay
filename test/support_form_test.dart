// Support form in Profile Help & Support + edited Terms (Gary 2026-12-21).
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/main.dart';
import 'package:trustpay/screens/help_screen.dart';
import 'package:trustpay/screens/legal_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/support_service.dart';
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

class _FakeAuth extends ChangeNotifier implements AuthService {
  _FakeAuth(this.signedIn);
  bool signedIn;
  @override
  User? get currentUser => null;
  @override
  String? get uid => signedIn ? 'u1' : null;
  @override
  Stream<User?> get authStateChanges => Stream.value(null);
  @override
  Future<void> signInWithGoogle() async {}
  @override
  Future<void> signOut() async {}
  @override
  bool get isSignedIn => signedIn;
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

class _FakeSupport implements SupportService {
  bool fail = false;
  final sent = <String>[];
  @override
  Future<void> submit({
    required String userId,
    required String userName,
    required String userEmail,
    required String category,
    required String message,
  }) async {
    if (fail) throw StateError('boom');
    sent.add('$category:$message');
  }

  @override
  Stream<List<SupportMessage>> watchMine(String userId) =>
      Stream.value(const []);
  @override
  Stream<List<SupportMessage>> watchAll() => Stream.value(const []);
  @override
  Future<void> markResolved(String id, {required String adminUid}) async {}
}

const _en = L10n(false);
const _my = L10n(true);

Widget _wrap(_FakeAuth auth, _FakeSupport svc, L10n l10n) => MultiProvider(
  providers: [
    ChangeNotifierProvider<AuthService>.value(value: auth),
    Provider<SupportService>.value(value: svc),
  ],
  child: MaterialApp(
    theme: TpTheme.light(),
    home: HelpScreen(l10n: l10n, myanmar: l10n.my, onLanguageChanged: (_) {}),
  ),
);

void main() {
  setUpAll(_loadFonts);

  test('edited Terms: no Gary, support form, private messenger, no badge', () {
    for (final l in [_en, _my]) {
      final terms = [
        'tmEscrowTitle',
        'tmEscrowBody',
        'tmFeeTitle',
        'tmFeeBody',
        'tmExpiryBody',
        'tmDisputeBody',
        'tmAccountBody',
        'tmRulesBody',
        'tmContactBody',
      ].map(l.call).join('\n');
      expect(terms, isNot(contains('Gary')));
      expect(terms.toLowerCase(), contains('support form'));
      expect(terms, contains('Admin Team'));
      expect(terms.toLowerCase(), contains('private messenger'));
      expect(terms.toLowerCase(), isNot(contains('badge')));
    }
    expect(_en('legalUpdated'), contains('21 December 2026'));
    expect(_my('tmEscrowTitle'), contains('(ကြားခံငွေထိန်းသိမ်းမှု)'));
    // Aligned texts: never details in app chat.
    expect(_en('accountSecureNote'), contains('private messenger'));
    expect(_en('accountEscrowNote'), contains('never in this app chat'));
    expect(_en('pvUseBody'), contains('private messenger'));
    expect(_my('accountSecureNote'), contains('private messenger'));
  });

  testWidgets('signed out prompt; signed in send success + failure visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final svc = _FakeSupport();
    await tester.pumpWidget(_wrap(_FakeAuth(false), svc, _my));
    await tester.pumpAndSettle();
    // FAQ/help first; Support section is lower, below the help
    // items (Gary 2026-12-24) — scroll down to reach it.
    expect(find.text(_my('howEscrowWorks')), findsOneWidget);
    expect(find.text(_my('signInToSupport')), findsNothing);
    await tester.scrollUntilVisible(
      find.text(_my('signInToSupport')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text(_my('signInToSupport')), findsOneWidget);

    await tester.pumpWidget(_wrap(_FakeAuth(true), svc, _my));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('supportOpenButton')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    // Form collapsed behind button until tapped.
    expect(find.byKey(const ValueKey('supportMessageField')), findsNothing);
    expect(find.byKey(const ValueKey('supportOpenButton')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('supportOpenButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('supportMessageField')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('supportMessageField')),
      'အော်ဒါ ပြဿနာ ရှိပါတယ်',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('supportCat-order')));
    await tester.tap(find.byKey(const ValueKey('supportCat-order')));
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('supportSendButton')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('supportSendButton')));
    await tester.pumpAndSettle();
    expect(svc.sent, ['order:အော်ဒါ ပြဿနာ ရှိပါတယ်']);
    expect(find.text(_my('supportSent')), findsOneWidget);
    expect(tester.takeException(), isNull);

    svc.fail = true;
    await tester.enterText(
      find.byKey(const ValueKey('supportMessageField')),
      'help me',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('supportSendButton')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('supportSendButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining(_my('supportFailed')), findsOneWidget);
  });

  testWidgets('golden: help & support Myanmar 390px', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_wrap(_FakeAuth(true), _FakeSupport(), _my));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/help_support_my_390.png'),
    );
  });

  testWidgets('golden: support form open Myanmar 390px', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_wrap(_FakeAuth(true), _FakeSupport(), _my));
    await tester.pumpAndSettle();
    // Support button is below the FAQ/help items — scroll to it.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('supportOpenButton')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('supportOpenButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('supportMessageField')), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('supportMessageField')),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/support_form_open_my_390.png'),
    );
  });

  testWidgets('golden: support button below help items Myanmar 390px',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_wrap(_FakeAuth(true), _FakeSupport(), _my));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('supportOpenButton')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    // Collapsed: button visible below the help cards, no form yet.
    expect(find.byKey(const ValueKey('supportMessageField')), findsNothing);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/support_collapsed_my_390.png'),
    );
  });

  testWidgets('bottom nav has 4 tabs, no Support tab; Profile has Help & Support',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();
    final nav = tester.widget<BottomNavigationBar>(
      find.byType(BottomNavigationBar),
    );
    expect(nav.items.length, 4);
    expect(
      nav.items.map((i) => i.label),
      isNot(contains(_en('support'))),
    );
    // App defaults to Myanmar; switch only if in English.
    if (find.text('EN').evaluate().isNotEmpty) {
      await tester.tap(find.text('EN'));
      await tester.pumpAndSettle();
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/bottom_nav_my_390.png'),
    );
    await tester.tap(find.text(_my('profile')));
    await tester.pumpAndSettle();
    expect(find.text(_my('help')), findsWidgets);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/profile_menu_my_390.png'),
    );
  });

  testWidgets('golden: terms Myanmar 390px', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: TpTheme.light(),
        home: TermsScreen(l10n: _my, myanmar: true, onLanguageChanged: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/terms_my_390.png'),
    );
  });

  testWidgets('golden: checklist Myanmar 390px', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: TpTheme.light(),
        home: Scaffold(
          body: ListView(
            children: [
              InfoCard(
                title: _my('handoverChecklist'),
                body: _my('accountSecureNote'),
                icon: Icons.checklist_outlined,
                highlight: TpColors.goldLight,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/checklist_my_390.png'),
    );
  });
}
