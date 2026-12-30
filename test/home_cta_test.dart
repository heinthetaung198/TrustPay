import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/language_scope.dart';
import 'package:trustpay/rates.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/home_screen.dart';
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

class _FakeAuthService extends ChangeNotifier implements AuthService {
  _FakeAuthService({
    this.signedIn = false,
    this.role = 'user',
    this.failSignIn = false,
    this.intent,
  });

  bool signedIn;
  String role;
  bool failSignIn;
  int signInCalls = 0;
  String? intent;

  @override
  User? get currentUser => null;
  @override
  String? get uid => signedIn ? 'test-uid' : null;
  @override
  Stream<User?> get authStateChanges => Stream.value(null);
  @override
  Future<void> signInWithGoogle() async {
    signInCalls++;
    if (failSignIn) throw StateError('sign-in failed');
    signedIn = true;
    notifyListeners();
  }

  @override
  Future<void> signOut() async {}
  @override
  bool get isSignedIn => signedIn;
  @override
  bool get isAdmin => role == 'admin';
  @override
  Stream<String> get roleStream => Stream.value(role);
  @override
  String get currentRole => role;
  @override
  bool get currentVerified => false;
  @override
  String? get currentDisplayName => null;
  @override
  String? get currentIntent => intent;
  @override
  bool get intentLoaded => true;
  @override
  Future<void> saveIntent(String value) async {
    intent = value;
    notifyListeners();
  }
}

const _en = L10n(false);
const _my = L10n(true);

Widget _wrap(_FakeAuthService auth, {bool myanmar = false}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(value: auth),
      ChangeNotifierProvider<RatesStore>.value(
        value: RatesStore(
          initialRates: LiveRates(
            updatedAt: DateTime(2026, 12, 29, 19),
            rates: demoRates,
            isLive: false,
          ),
        ),
      ),
    ],
    child: MaterialApp(
      theme: TpTheme.light(),
      builder: (context, child) =>
          LanguageScope(myanmar: myanmar, child: child!),
      home: Scaffold(
        body: HomeScreen(l10n: myanmar ? _my : _en, onLanguageChanged: (_) {}),
      ),
    ),
  );
}

Future<void> _pump390(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('signed out: prominent Google sign-in on Home', (tester) async {
    final auth = _FakeAuthService();
    await _pump390(tester, _wrap(auth));

    expect(find.byKey(const ValueKey('homeCtaCard')), findsOneWidget);
    expect(find.text(_en('homeMerchantTitle')), findsOneWidget);
    expect(find.text(_en('homeMerchantEarnings')), findsOneWidget);
    expect(find.byKey(const ValueKey('homeSignInButton')), findsOneWidget);
    expect(find.text(_en('homeGoogleSignIn')), findsOneWidget);
    expect(find.byType(GoogleGMark), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('homeSignInButton')));
    await tester.pumpAndSettle();
    expect(auth.signInCalls, 1);
    // After sign-in (not via apply) the onboarding question shows.
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('onboardingUserButton')));
    await tester.pumpAndSettle();
    expect(auth.intent, 'user');
    // Answered: Ads card back on top, merchant hero gone.
    expect(find.byKey(const ValueKey('homeAdsCard')), findsOneWidget);
    expect(find.byKey(const ValueKey('homeCtaCard')), findsNothing);
  });

  testWidgets('question: Merchant choice opens agent intro', (tester) async {
    final auth = _FakeAuthService(signedIn: true);
    await _pump390(tester, _wrap(auth));
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('onboardingMerchantButton')));
    await tester.pumpAndSettle();
    expect(auth.intent, 'merchant');
    expect(find.text(_en('becomeAgent')), findsOneWidget);
  });

  testWidgets('signed out: Agent apply signs in then opens intro', (
    tester,
  ) async {
    final auth = _FakeAuthService();
    await _pump390(tester, _wrap(auth));

    await tester.tap(find.byKey(const ValueKey('homeAgentApplyButton')));
    await tester.pumpAndSettle();

    expect(auth.signInCalls, 1);
    expect(find.text(_en('becomeAgent')), findsOneWidget);
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsNothing);
    // Exit without applying -> question appears.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsOneWidget);
  });

  testWidgets(
      'signed out pending agent: apply signs in to pending state, no form',
      (tester) async {
    final auth = _FakeAuthService(role: 'agent-pending');
    await _pump390(tester, _wrap(auth));
    await tester.tap(find.byKey(const ValueKey('homeAgentApplyButton')));
    await tester.pumpAndSettle();
    expect(auth.signInCalls, 1);
    expect(find.byKey(const ValueKey('applicationPendingState')),
        findsOneWidget);
    expect(find.text(_en('becomeAgent')), findsNothing);
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsNothing);
  });

  testWidgets('signed out agent: apply signs in to dashboard, no form',
      (tester) async {
    final auth = _FakeAuthService(role: 'agent');
    await _pump390(tester, _wrap(auth));
    await tester.tap(find.byKey(const ValueKey('homeAgentApplyButton')));
    await tester.pumpAndSettle();
    expect(auth.signInCalls, 1);
    expect(find.text(_en('becomeAgent')), findsNothing);
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed out: sign-in failure is visible', (tester) async {
    final auth = _FakeAuthService(failSignIn: true);
    await _pump390(tester, _wrap(auth));

    await tester.tap(find.byKey(const ValueKey('homeSignInButton')));
    await tester.pumpAndSettle();

    expect(auth.signInCalls, 1);
    expect(find.text(_en('somethingWentWrong')), findsOneWidget);
    expect(find.byKey(const ValueKey('homeSignInButton')), findsOneWidget);
  });

  testWidgets('signed-in answered user: Ads card on top', (tester) async {
    final auth = _FakeAuthService(signedIn: true, intent: 'user');
    await _pump390(tester, _wrap(auth));
    expect(find.byKey(const ValueKey('homeAdsCard')), findsOneWidget);
    expect(find.byKey(const ValueKey('homeCtaCard')), findsNothing);
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsNothing);
  });

  testWidgets('pending, agent and admin states', (tester) async {
    await _pump390(
      tester,
      _wrap(_FakeAuthService(signedIn: true, role: 'agent-pending')),
    );
    expect(find.byKey(const ValueKey('homeAdsCard')), findsOneWidget);
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsNothing);

    await _pump390(
      tester,
      _wrap(_FakeAuthService(signedIn: true, role: 'agent')),
    );
    expect(find.byKey(const ValueKey('homeAdsCard')), findsOneWidget);
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsNothing);

    await _pump390(
      tester,
      _wrap(_FakeAuthService(signedIn: true, role: 'admin')),
    );
    expect(find.byKey(const ValueKey('homeAdsCard')), findsOneWidget);
    expect(find.byKey(const ValueKey('onboardingQuestion')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Myanmar signed-out Home CTA at 390px (golden)', (tester) async {
    await _pump390(tester, _wrap(_FakeAuthService(), myanmar: true));
    expect(find.text(_my('homeMerchantTitle')), findsOneWidget);
    expect(find.text(_my('homeGoogleSignIn')), findsOneWidget);
    expect(find.byType(GoogleGMark), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home_cta_signed_out_my_390.png'),
    );
  });

  testWidgets('Myanmar onboarding question at 390px (golden)', (tester) async {
    await _pump390(
      tester,
      _wrap(_FakeAuthService(signedIn: true), myanmar: true),
    );
    expect(find.text(_my('onboardingQuestion')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/onboarding_question_my_390.png'),
    );
  });

  testWidgets('Myanmar signed-in Home Ads at 390px (golden)', (tester) async {
    await _pump390(
      tester,
      _wrap(_FakeAuthService(signedIn: true, intent: 'user'),
          myanmar: true),
    );
    expect(find.byKey(const ValueKey('homeAdsCard')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home_cta_signed_in_my_390.png'),
    );
  });
}
