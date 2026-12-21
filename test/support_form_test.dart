// Support form tab + edited Terms (Gary 2026-12-21).
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/screens/legal_screen.dart';
import 'package:trustpay/screens/support_screen.dart';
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
    home: Scaffold(body: SupportScreen(l10n: l10n)),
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
    expect(find.text(_my('signInToSupport')), findsOneWidget);

    await tester.pumpWidget(_wrap(_FakeAuth(true), svc, _my));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('supportMessageField')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('supportMessageField')),
      'အော်ဒါ ပြဿနာ ရှိပါတယ်',
    );
    await tester.tap(find.byKey(const ValueKey('supportCat-order')));
    await tester.pump();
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
    await tester.tap(find.byKey(const ValueKey('supportSendButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining(_my('supportFailed')), findsOneWidget);
  });

  testWidgets('golden: support tab Myanmar 390px', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_wrap(_FakeAuth(true), _FakeSupport(), _my));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/support_my_390.png'),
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
