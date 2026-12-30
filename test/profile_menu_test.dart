import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/main.dart';
import 'package:trustpay/screens/boost_screen.dart';
import 'package:trustpay/screens/help_screen.dart';
import 'package:trustpay/screens/profile_screen.dart';
import 'package:trustpay/screens/settings_screen.dart';
import 'package:trustpay/screens/wallet_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/widgets.dart';

/// Loads the real fonts (Roboto + Noto Sans Myanmar + MaterialIcons)
/// from this VM so text measures like a real phone — the Ahem test
/// font gives every glyph a full advance, so Myanmar strings
/// (with combining marks) measure far wider than on a phone and
/// trip false overflows. Same pattern as widget_test.dart: loaded
/// ONCE in setUpAll, never inside a testWidgets body (FontLoader
/// inside testWidgets hangs forever on this VM).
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

/// Minimal fake auth (same shape as agent_ui_test's fake, kept
/// local — test files are not importable from each other).
class _FakeAuthService extends ChangeNotifier implements AuthService {
  _FakeAuthService({this.signedIn = false, this.role = 'user'});

  bool signedIn;
  String role;
  int signInCalls = 0;
  int signOutCalls = 0;

  @override
  User? get currentUser => null; // firebase_auth User has no ctor.

  @override
  String? get uid => signedIn ? 'test-uid' : null;

  @override
  Stream<User?> get authStateChanges => Stream.value(currentUser);

  @override
  Future<void> signInWithGoogle() async {
    signInCalls++;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }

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
  String? get currentIntent => 'user';
  @override
  bool get intentLoaded => true;
  @override
  Future<void> saveIntent(String intent) async {}
}

const _l10n = L10n(false);
const _l10nMy = L10n(true);

Widget _wrap(Widget child, {_FakeAuthService? auth}) {
  // MultiProvider with an empty providers list throws, so only
  // wrap when there is actually a provider to register.
  // The real app theme (incl. the Noto Sans Myanmar fallback)
  // so Myanmar measures like on a phone.
  final app = MaterialApp(theme: TpTheme.light(), home: Scaffold(body: child));
  if (auth == null) return app;
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(value: auth),
    ],
    child: app,
  );
}

/// 390px-wide phone viewport (the width Gary's phone checks run
/// at). Height is a normal phone height; the screens scroll, so
/// only a horizontal overflow can fail.
Future<void> _pump390(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

/// Full app, tall viewport so the lazy ListViews build all
/// children at once (same pattern as widget_test.dart).
Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(const TrustPayApp());
  await tester.pumpAndSettle();
}

/// Tall 390px viewport: all ListView children build at once, so
/// content below the fold can be asserted without scrolling.
Future<void> _pumpTall(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(390, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

Future<void> _openProfile(WidgetTester tester) async {
  await tester.tap(find.text('Profile'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  group('Profile menu — every item works', () {
    testWidgets('My Orders calls onOpenOrders', (tester) async {
      var called = 0;
      await _pump390(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _l10n,
                  onOpenOrders: () => called++,
                  onLanguageChanged: (_) {}),
              auth: _FakeAuthService(signedIn: true)));
      await tester.tap(find.text(_l10n('myOrders')));
      expect(called, 1);
    });

    testWidgets('My Orders opens the Orders tab in the full app',
        (tester) async {
      await _pumpApp(tester);
      await _openProfile(tester);
      await tester.tap(find.text(_l10n('myOrders')));
      await tester.pumpAndSettle();
      // The Orders tab is the role-scoped order list; signed
      // out in the full app it shows the sign-in prompt.
      expect(find.byKey(const ValueKey('ordersSignInPrompt')),
          findsOneWidget);
    });

    testWidgets('Boost opens the Boost screen', (tester) async {
      await _pump390(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _l10n,
                  onOpenOrders: () {},
                  onLanguageChanged: (_) {}),
              auth: _FakeAuthService(signedIn: true)));
      await tester.tap(find.text(_l10n('boostListing')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n('whatIsBoost')), findsOneWidget);
      // Honest about price: no fixed price in the app, ask Admin.
      expect(find.text(_l10n('boostPriceBody')), findsOneWidget);
      expect(find.text(_l10n('boostNextStepBody')), findsOneWidget);
    });

    testWidgets('Wallet opens with the honest no-balance message',
        (tester) async {
      await _pump390(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _l10n,
                  onOpenOrders: () {},
                  onLanguageChanged: (_) {}),
              auth: _FakeAuthService(signedIn: true)));
      await tester.tap(find.text(_l10n('wallet')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n('walletNoBalance')), findsOneWidget);
      expect(find.text(_l10n('walletNoBalanceBody')), findsOneWidget);
      expect(find.text(_l10n('walletFeeTitle')), findsOneWidget);
    });

    testWidgets('Settings opens and switches language', (tester) async {
      bool? picked;
      await _pump390(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _l10n,
                  onOpenOrders: () {},
                  onLanguageChanged: (v) => picked = v),
              auth: _FakeAuthService(signedIn: true)));
      await tester.tap(find.text(_l10n('settings')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n('language')), findsOneWidget);
      // The row keys disambiguate from the AppBar toggle, which
      // also shows 'မြန်မာ' in English mode.
      await tester.tap(find.byKey(const ValueKey('languageMyanmarOption')));
      expect(picked, true);
      await tester.pumpAndSettle();
      // Picking a language pops Settings (it keeps the old L10n,
      // so Profile rebuilds in the new language instead) — reopen
      // it to tap the other row.
      await tester.tap(find.text(_l10n('settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('languageEnglishOption')));
      expect(picked, false);
    });

    testWidgets('Settings sign out calls signOut when signed in',
        (tester) async {
      final auth = _FakeAuthService(signedIn: true);
      await _pump390(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _l10n,
                  onOpenOrders: () {},
                  onLanguageChanged: (_) {}),
              auth: auth));
      await tester.tap(find.text(_l10n('settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settingsSignOutButton')));
      await tester.pumpAndSettle();
      expect(auth.signOutCalls, 1);
    });

    testWidgets('Help opens with the escrow explanation',
        (tester) async {
      // Tall viewport: the Help ListView is lazy, so below-fold
      // cards only build once scrolled to — 2000px builds them
      // all at once.
      await _pumpTall(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _l10n,
                  onOpenOrders: () {},
                  onLanguageChanged: (_) {}),
              auth: _FakeAuthService(signedIn: true)));
      await tester.tap(find.text(_l10n('help')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n('howEscrowWorks')), findsOneWidget);
      expect(find.text(_l10n('howEscrowWorksBody')), findsOneWidget);
      expect(find.text(_l10n('paymentsManualTitle')), findsOneWidget);
    });

    testWidgets('menu rows are separated by hairline dividers',
        (tester) async {
      await _pump390(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _l10n,
                  onOpenOrders: () {},
                  onLanguageChanged: (_) {}),
              auth: _FakeAuthService(signedIn: true)));
      expect(find.byType(Divider), findsWidgets);
    });
  });

  group('Settings language switch in the full app', () {
    testWidgets('switching to Myanmar rebuilds Profile in Myanmar',
        (tester) async {
      await _pumpApp(tester);
      await _openProfile(tester);
      await tester.tap(find.text(_l10n('settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('languageMyanmarOption')));
      await tester.pumpAndSettle();
      // Gary 2026-12-19: language switch rebuilds IN PLACE —
      // Settings stays open, now in Myanmar; Back then shows
      // Profile in Myanmar too.
      expect(find.text(_l10nMy('language')), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text(_l10nMy('myOrders')), findsOneWidget);
      expect(find.text(_l10n('myOrders')), findsNothing);
    });
  });

  group('New screens at 390px — no overflow, EN + Myanmar', () {
    testWidgets('Settings at 390px', (tester) async {
      for (final l10n in [_l10n, _l10nMy]) {
        await _pump390(
            tester,
            _wrap(SettingsScreen(
                l10n: l10n,
                myanmar: l10n.my,
                onLanguageChanged: (_) {})));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Help at 390px', (tester) async {
      for (final l10n in [_l10n, _l10nMy]) {
        await _pump390(tester, _wrap(HelpScreen(l10n: l10n, myanmar: l10n.my, onLanguageChanged: (_) {})));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Boost at 390px', (tester) async {
      for (final l10n in [_l10n, _l10nMy]) {
        await _pump390(tester, _wrap(BoostScreen(l10n: l10n, myanmar: l10n.my, onLanguageChanged: (_) {})));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Wallet at 390px', (tester) async {
      for (final l10n in [_l10n, _l10nMy]) {
        await _pump390(tester, _wrap(WalletScreen(l10n: l10n, myanmar: l10n.my, onLanguageChanged: (_) {})));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Profile (Myanmar, signed in agent) at 390px',
        (tester) async {
      await _pump390(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _l10nMy,
                  onOpenOrders: () {},
                  onLanguageChanged: (_) {}),
              auth: _FakeAuthService(signedIn: true, role: 'agent')));
      expect(tester.takeException(), isNull);
      expect(find.text(_l10nMy('agentDashboard')), findsOneWidget);
    });
  });

  group('Polished screens at 390px — goldens (Myanmar)', () {
    testWidgets('shared AppBar fits at 390px: back arrow, pill, bell',
        (tester) async {
      await _pump390(
          tester, _wrap(HelpScreen(l10n: _l10nMy, myanmar: true, onLanguageChanged: (_) {})));
      // The whole bar is on screen: blue back arrow at the left,
      // language pill and bell at the right, nothing cut off.
      expect(find.byType(BackButton), findsOneWidget);
      expect(
          tester.widget<BackButton>(find.byType(BackButton)).color,
          TpColors.blue);
      expect(find.text('မြန်မာ'), findsOneWidget);
      final bell = tester.getRect(find.byIcon(Icons.notifications_outlined));
      expect(bell.right, lessThanOrEqualTo(390));
      expect(bell.left, greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Settings (Myanmar)', (tester) async {
      await _pump390(
          tester,
          _wrap(
              SettingsScreen(
                  l10n: _l10nMy,
                  myanmar: true,
                  onLanguageChanged: (_) {}),
              auth: _FakeAuthService(signedIn: true)));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/settings_my_390.png'),
      );
    });

    testWidgets('Help (Myanmar)', (tester) async {
      await _pump390(
          tester, _wrap(HelpScreen(l10n: _l10nMy, myanmar: true, onLanguageChanged: (_) {})));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/help_my_390.png'),
      );
    });

    testWidgets('Boost (Myanmar)', (tester) async {
      await _pump390(
          tester, _wrap(BoostScreen(l10n: _l10nMy, myanmar: true, onLanguageChanged: (_) {})));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/boost_my_390.png'),
      );
    });

    testWidgets('Wallet (Myanmar)', (tester) async {
      await _pump390(
          tester, _wrap(WalletScreen(l10n: _l10nMy, myanmar: true, onLanguageChanged: (_) {})));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/wallet_my_390.png'),
      );
    });
  });
}
