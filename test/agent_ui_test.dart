import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/agent_application_screen.dart';
import 'package:trustpay/screens/agent_apply_intro_screen.dart';
import 'package:trustpay/screens/agent_dashboard_screen.dart';
import 'package:trustpay/screens/dashboard_screen.dart';
import 'package:trustpay/screens/marketplace_screen.dart';
import 'package:trustpay/screens/profile_screen.dart';
import 'package:trustpay/services/applications_service.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/listings_service.dart';
import 'package:trustpay/services/listings_store.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/widgets.dart';

/// Fakes for the data-layer services. The real services hit
/// Firebase; these record calls and serve canned streams so the
/// agent UI can be tested without any backend.
class FakeAuthService extends ChangeNotifier implements AuthService {
  FakeAuthService({
    this.signedIn = false,
    this.role = 'user',
    this.admin = false,
    this.uidValue,
  });

  bool signedIn;
  String role;
  bool admin;
  String? uidValue;
  int signInCalls = 0;
  int signOutCalls = 0;

  @override
  User? get currentUser => null; // firebase_auth User has no ctor.

  @override
  String? get uid => uidValue;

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
  bool get isAdmin => admin;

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

class FakeApplicationsService implements ApplicationsService {
  List<AgentApplication> pending = [];
  ({String name, String contact, List<String> currencies})? submitted;
  final List<({String uid, bool approved})> decisions = [];

  @override
  Future<void> submitApplication({
    required String name,
    required String contact,
    required List<String> currencies,
  }) async {
    submitted = (name: name, contact: contact, currencies: currencies);
  }

  @override
  Stream<List<AgentApplication>> watchPendingApplications() =>
      Stream.value(pending);

  @override
  Future<void> decideApplication(String uid, bool approved,
      {String? note}) async {
    decisions.add((uid: uid, approved: approved));
  }
}

class FakeListingsStore extends ChangeNotifier implements ListingsStore {
  List<Listing> mine = [];
  final List<Listing> added = [];
  final List<Listing> updated = [];
  final Map<String, bool> activeSet = {};

  @override
  List<Listing> get listings => List.unmodifiable(mine);

  @override
  Future<void> addListing(Listing listing) async {
    added.add(listing);
    mine = [listing, ...mine];
    notifyListeners();
  }

  @override
  Future<void> updateListing(Listing listing) async {
    updated.add(listing);
  }

  @override
  Future<void> setListingActive(String id, bool active) async {
    activeSet[id] = active;
  }

  @override
  Stream<List<Listing>> watchMyListings(String uid) =>
      Stream.value(mine);
}

class FakeOrdersService implements OrdersService {
  List<Order> agentOrders = [];
  List<Order> buyerOrders = [];
  List<Order> allOrders = [];

  @override
  Future<String> createOrder(Order order) async => 'order1';

  @override
  Stream<List<Order>> watchOrdersForBuyer(String uid) =>
      Stream.value(buyerOrders);

  @override
  Stream<List<Order>> watchOrdersForAgent(String uid) =>
      Stream.value(agentOrders);

  @override
  Stream<List<Order>> watchAllOrders() => Stream.value(allOrders);
  @override
  Stream<Order?> watchOrder(String orderId) => Stream.value(null);

  @override
  Future<void> updateOrderStatus(String orderId, String status, {String? cancelReason}) async {}
  @override
  Future<bool> expireOrderIfNeeded(Order order) async => false;
  @override
  Future<String> sendPing(String orderId) async => 'sent';
}


/// Real fonts so text measures like a phone (the Ahem test font
/// overflows rows that fit on a real device). Loaded ONCE in
/// setUpAll — FontLoader inside testWidgets hangs on this VM.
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

const _l10n = L10n(false);

Widget _wrap(Widget child,
    {FakeAuthService? auth,
    FakeApplicationsService? apps,
    ListingsStore? listings,
    FakeOrdersService? orders}) {
  return MultiProvider(
    providers: [
      if (auth != null) ChangeNotifierProvider<AuthService>.value(value: auth),
      if (apps != null)
        Provider<ApplicationsService>.value(value: apps),
      if (listings != null)
        ChangeNotifierProvider<ListingsStore>.value(value: listings),
      if (orders != null) Provider<OrdersService>.value(value: orders),
      // MarketplaceScreen watches the live rates store.
      ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
    ],
    child: MaterialApp(
      theme: TpTheme.light(),
      home: Scaffold(body: child),
    ),
  );
}

Future<void> _pump(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(400, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  group('AgentApplicationScreen', () {
    testWidgets('validation blocks empty submit', (tester) async {
      final apps = FakeApplicationsService();
      await _pump(
          tester,
          _wrap(AgentApplicationScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              apps: apps,
              auth: FakeAuthService(signedIn: true)));
      await tester.tap(find.byKey(const ValueKey('submitApplicationButton')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n('enterYourName')), findsOneWidget);
      expect(find.text(_l10n('enterContact')), findsOneWidget);
      expect(find.text(_l10n('selectAtLeastOneCurrency')), findsOneWidget);
      expect(apps.submitted, isNull);
    });

    testWidgets('valid submit calls the service and shows pending',
        (tester) async {
      final apps = FakeApplicationsService();
      await _pump(
          tester,
          _wrap(AgentApplicationScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              apps: apps,
              auth: FakeAuthService(signedIn: true)));
      await tester.enterText(
          find.byKey(const ValueKey('applicationNameField')), 'Aung');
      await tester.enterText(
          find.byKey(const ValueKey('applicationContactField')),
          '@aung_mm');
      await tester.tap(find.text('USD'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('submitApplicationButton')));
      await tester.pumpAndSettle();
      expect(apps.submitted?.name, 'Aung');
      expect(apps.submitted?.contact, '@aung_mm');
      expect(apps.submitted?.currencies, ['USD']);
      expect(find.byKey(const ValueKey('applicationPendingState')),
          findsOneWidget);
      // The submitted (pending) view keeps the shared top bar,
      // so back is the AppBar's blue back arrow.
      expect(find.byType(BackButton), findsOneWidget);
    });
  });

  group('DashboardScreen routing', () {
    testWidgets('signed out shows the Google-style sign-in prompt',
        (tester) async {
      final auth = FakeAuthService(signedIn: false);
      await _pump(tester,
          _wrap(DashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}), auth: auth));
      const buttonKey = ValueKey('dashboardSignInButton');
      expect(find.byKey(buttonKey), findsOneWidget);
      // Google style: white background, 1px border, G mark, same label.
      final button = tester.widget<OutlinedButton>(find.descendant(
          of: find.byKey(buttonKey), matching: find.byType(OutlinedButton)));
      expect(button.style?.backgroundColor?.resolve({}), Colors.white);
      expect(button.style?.side?.resolve({}),
          const BorderSide(color: TpColors.border));
      expect(
          find.descendant(
              of: find.byKey(buttonKey), matching: find.byType(GoogleGMark)),
          findsOneWidget);
      expect(find.text(_l10n('signInWithGoogle')), findsOneWidget);
      await tester.tap(find.byKey(buttonKey));
      await tester.pumpAndSettle();
      expect(auth.signInCalls, 1);
    });

    testWidgets('role user sees the agent intro, not the bare form',
        (tester) async {
      await _pump(
          tester,
          _wrap(DashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'user'),
              apps: FakeApplicationsService()));
      expect(find.byKey(const ValueKey('agentApplyIntro')), findsOneWidget);
      expect(find.text(_l10n('agentIntroNoNeed')), findsOneWidget);
      expect(find.byKey(const ValueKey('applicationNameField')),
          findsNothing);
      // Compact Apply: an outlined 220px button, not the old
      // full-width solid-blue slab.
      final applyFinder = find.byKey(const ValueKey('introApplyButton'));
      expect(tester.widget(applyFinder), isA<OutlinedButton>());
      final applyButton = tester.widget<OutlinedButton>(applyFinder);
      expect(applyButton.style?.backgroundColor?.resolve({}), Colors.white);
      expect(applyButton.style?.side?.resolve({}),
          const BorderSide(color: TpColors.blue));
      expect(tester.getSize(applyFinder).width, 220);
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('agentApplyIntro')),
              matching: find.byType(ElevatedButton)),
          findsNothing);
      // Back is the AppBar's blue back arrow (the intro's old
      // in-content "← Back" button is gone).
      expect(find.byKey(const ValueKey('agentIntroBackButton')),
          findsNothing);
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(applyFinder);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('applicationNameField')),
          findsOneWidget);
    });

    testWidgets('intro has the AppBar back arrow, no in-content Back button',
        (tester) async {
      // Back is the AppBar's blue back arrow everywhere now —
      // the intro's old in-content "← Back" button is gone.
      await _pump(
          tester,
          _wrap(DashboardScreen(
                  l10n: _l10n,
                  myanmar: false,
                  onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'user'),
              apps: FakeApplicationsService()));
      expect(find.byKey(const ValueKey('agentApplyIntro')), findsOneWidget);
      expect(find.byKey(const ValueKey('agentIntroBackButton')),
          findsNothing);
      expect(find.byType(BackButton), findsOneWidget);
      final back = tester.widget<BackButton>(find.byType(BackButton));
      expect(back.color, TpColors.blue);
    });

    testWidgets('application form AppBar back button pops the route',
        (tester) async {
      await _pump(
          tester,
          _wrap(
              Builder(
                builder: (context) => TextButton(
                  key: const ValueKey('openFormButton'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AgentApplicationScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
              apps: FakeApplicationsService(),
              auth: FakeAuthService(signedIn: true)));
      await tester.tap(find.byKey(const ValueKey('openFormButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('applicationNameField')),
          findsOneWidget);
      // The pushed form's AppBar renders an automatic back arrow.
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('applicationNameField')),
          findsNothing);
      expect(find.byKey(const ValueKey('openFormButton')), findsOneWidget);
    });

    testWidgets('pushed intro screen back controls pop the route',
        (tester) async {
      await _pump(
          tester,
          _wrap(
              Builder(
                builder: (context) => TextButton(
                  key: const ValueKey('openIntroButton'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AgentApplyIntroScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
              auth: FakeAuthService(signedIn: true, role: 'user'),
              apps: FakeApplicationsService()));
      await tester.tap(find.byKey(const ValueKey('openIntroButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('agentApplyIntro')), findsOneWidget);
      // Only the AppBar back arrow now (the intro's own Back
      // control is gone) — tapping it pops the route.
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.byKey(const ValueKey('agentIntroBackButton')),
          findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('agentApplyIntro')), findsNothing);
      expect(find.byKey(const ValueKey('openIntroButton')), findsOneWidget);
    });

    testWidgets('role agent-pending sees the pending state',
        (tester) async {
      await _pump(
          tester,
          _wrap(DashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(
                  signedIn: true, role: 'agent-pending')));
      expect(find.byKey(const ValueKey('applicationPendingState')),
          findsOneWidget);
    });

    testWidgets('role agent sees the agent dashboard', (tester) async {
      await _pump(
          tester,
          _wrap(DashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent'),
              listings: FakeListingsStore(),
              orders: FakeOrdersService()));
      expect(find.byKey(const ValueKey('newListingButton')), findsOneWidget);
    });

    testWidgets('role admin sees the panel + agent dashboard link',
        (tester) async {
      await _pump(
          tester,
          _wrap(DashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(
                  signedIn: true, role: 'admin', admin: true),
              apps: FakeApplicationsService(),
              listings: FakeListingsStore(),
              orders: FakeOrdersService()));
      expect(find.text(_l10n('pendingApplications')), findsOneWidget);
      expect(find.byKey(const ValueKey('viewAgentDashboardButton')),
          findsOneWidget);
      // The link still works: tapping opens the pushed Agent
      // Dashboard (with its AppBar back arrow).
      await tester.tap(find.byKey(const ValueKey('viewAgentDashboardButton')));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.byKey(const ValueKey('newListingButton')), findsOneWidget);
    });
  });

  group('Marketplace post-button removal', () {
    testWidgets('no public post button; signed-out user sees Google sign in',
        (tester) async {
      await _pump(
          tester,
          _wrap(
              MarketplaceScreen(l10n: _l10n, onOpenEscrow: (_) {}, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: false),
              listings: FakeListingsStore()));
      expect(find.byKey(const ValueKey('postListingButton')), findsNothing);
      const buttonKey = ValueKey('marketplaceSignInButton');
      expect(find.byKey(buttonKey), findsOneWidget);
      final button = tester.widget<OutlinedButton>(find.descendant(
          of: find.byKey(buttonKey), matching: find.byType(OutlinedButton)));
      expect(button.style?.backgroundColor?.resolve({}), Colors.white);
      expect(button.style?.side?.resolve({}),
          const BorderSide(color: TpColors.border));
      expect(
          find.descendant(
              of: find.byKey(buttonKey), matching: find.byType(GoogleGMark)),
          findsOneWidget);
      expect(find.text(_l10n('signInWithGoogle')), findsOneWidget);
    });

    testWidgets('signed-in non-agent sees NO apply button (Profile only)',
        (tester) async {
      await _pump(
          tester,
          _wrap(
              MarketplaceScreen(l10n: _l10n, onOpenEscrow: (_) {}, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'user'),
              listings: FakeListingsStore()));
      expect(find.byKey(const ValueKey('postListingButton')), findsNothing);
      expect(find.byKey(const ValueKey('applyAgentButton')), findsNothing);
      expect(find.text(_l10n('applyToBeAgent')), findsNothing);
      expect(find.byKey(const ValueKey('marketplaceSignInButton')),
          findsNothing);
    });

    testWidgets('marketplace Myanmar 390 signed-in user, no apply button',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await _pump(
          tester,
          _wrap(
              MarketplaceScreen(l10n: const L10n(true), onOpenEscrow: (_) {}, myanmar: true, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'user'),
              listings: FakeListingsStore()));
      expect(find.byKey(const ValueKey('applyAgentButton')), findsNothing);
      expect(find.text(const L10n(true)('applyToBeAgent')), findsNothing);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/marketplace_no_apply_my_390.png'));
    });

    testWidgets('agent sees no dashboard button on the Marketplace',
        (tester) async {
      await _pump(
          tester,
          _wrap(
              MarketplaceScreen(l10n: _l10n, onOpenEscrow: (_) {}, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent'),
              listings: FakeListingsStore()));
      // Removed 2026-12-07: Profile is the dashboard entry
      // point, so the Marketplace button was redundant.
      expect(find.byKey(const ValueKey('agentDashboardButton')),
          findsNothing);
      expect(find.byKey(const ValueKey('applyAgentButton')), findsNothing);
      // Currency filters + Buy/Sell toggle + empty state still show.
      expect(find.text('USD'), findsOneWidget);
      expect(find.text(_l10n('buy')), findsOneWidget);
      expect(find.text(_l10n('sell')), findsOneWidget);
      expect(find.text(_l10n('noListings')), findsOneWidget);
      expect(find.text(_l10n('noListingsSub')), findsOneWidget);
    });

    testWidgets('admin sees no dashboard button on the Marketplace',
        (tester) async {
      await _pump(
          tester,
          _wrap(
              MarketplaceScreen(l10n: _l10n, onOpenEscrow: (_) {}, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(
                  signedIn: true, role: 'admin', admin: true),
              listings: FakeListingsStore()));
      expect(find.byKey(const ValueKey('agentDashboardButton')),
          findsNothing);
      expect(find.byKey(const ValueKey('applyAgentButton')), findsNothing);
      expect(find.text('USD'), findsOneWidget);
      expect(find.text(_l10n('noListings')), findsOneWidget);
    });
  });

  group('ProfileScreen', () {
    testWidgets('signed out shows Google sign-in', (tester) async {
      await _pump(
          tester,
          _wrap(ProfileScreen(l10n: _l10n, onOpenOrders: () {}, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: false)));
      const buttonKey = ValueKey('profileSignInButton');
      expect(find.byKey(buttonKey), findsOneWidget);
      final button = tester.widget<OutlinedButton>(find.descendant(
          of: find.byKey(buttonKey), matching: find.byType(OutlinedButton)));
      expect(button.style?.backgroundColor?.resolve({}), Colors.white);
      expect(button.style?.side?.resolve({}),
          const BorderSide(color: TpColors.border));
      expect(
          find.descendant(
              of: find.byKey(buttonKey), matching: find.byType(GoogleGMark)),
          findsOneWidget);
      expect(find.text(_l10n('signInWithGoogle')), findsOneWidget);
    });

    testWidgets('apply menu entry shows the intro first, then the form',
        (tester) async {
      await _pump(
          tester,
          _wrap(ProfileScreen(l10n: _l10n, onOpenOrders: () {}, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'user'),
              apps: FakeApplicationsService()));
      await tester.tap(find.text(_l10n('applyToBeAgent')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('agentApplyIntro')), findsOneWidget);
      expect(find.byKey(const ValueKey('applicationNameField')),
          findsNothing);
      await tester.tap(find.byKey(const ValueKey('introApplyButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('applicationNameField')),
          findsOneWidget);
    });

    testWidgets('signed in shows role, no sign out button in Profile',
        (tester) async {
      await _pump(
          tester,
          _wrap(ProfileScreen(l10n: _l10n, onOpenOrders: () {}, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent')));
      // Gary 2026-12-24: no Sign out button in Profile.
      expect(find.byKey(const ValueKey('signOutButton')), findsNothing);
      expect(find.text(_l10n('signOut')), findsNothing);
      expect(find.text(_l10n('roleAgent')), findsWidgets);
      // Profile is the single home for agent actions (the Agent
      // tab is gone): an agent's menu shows "Agent Dashboard",
      // not the old bare "Agent" entry.
      expect(find.text(_l10n('agentDashboard')), findsOneWidget);
      expect(find.text(_l10n('applyToBeAgent')), findsNothing);
    });
  });

  // 2026-12-07 — the Agent tab is gone; Profile is the single
  // home for agent actions, with ONE role-conditional menu entry.
  group('ProfileScreen agent menu entry (role-conditional)', () {
    testWidgets('signed out shows no agent entry', (tester) async {
      await _pump(
          tester,
          _wrap(ProfileScreen(l10n: _l10n, onOpenOrders: () {}, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: false)));
      expect(find.text(_l10n('applyToBeAgent')), findsNothing);
      expect(find.text(_l10n('agentDashboard')), findsNothing);
      expect(find.text(_l10n('adminPanel')), findsNothing);
      expect(find.text(_l10n('applicationPending')), findsNothing);
      // The other menu items are still there.
      expect(find.text(_l10n('myOrders')), findsOneWidget);
      expect(find.text(_l10n('settings')), findsOneWidget);
    });

    testWidgets('agent taps Agent Dashboard and reaches the dashboard',
        (tester) async {
      await _pump(
          tester,
          _wrap(ProfileScreen(l10n: _l10n, onOpenOrders: () {}, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent'),
              listings: FakeListingsStore(),
              orders: FakeOrdersService()));
      await tester.tap(find.text(_l10n('agentDashboard')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('newListingButton')), findsOneWidget);
    });

    testWidgets('pending shows the pending entry and opens the pending view',
        (tester) async {
      await _pump(
          tester,
          _wrap(ProfileScreen(l10n: _l10n, onOpenOrders: () {}, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent-pending')));
      expect(find.text(_l10n('applicationPending')), findsOneWidget);
      expect(find.text(_l10n('applyToBeAgent')), findsNothing);
      expect(find.text(_l10n('agentDashboard')), findsNothing);
      await tester.tap(find.text(_l10n('applicationPending')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('applicationPendingState')),
          findsOneWidget);
    });

    testWidgets('admin shows Admin Panel and opens the admin panel',
        (tester) async {
      await _pump(
          tester,
          _wrap(ProfileScreen(l10n: _l10n, onOpenOrders: () {}, onLanguageChanged: (_) {}),
              auth: FakeAuthService(
                  signedIn: true, role: 'admin', admin: true),
              listings: FakeListingsStore(),
              orders: FakeOrdersService()));
      expect(find.text(_l10n('adminPanel')), findsOneWidget);
      expect(find.text(_l10n('applyToBeAgent')), findsNothing);
      expect(find.text(_l10n('agentDashboard')), findsNothing);
      await tester.tap(find.text(_l10n('adminPanel')));
      await tester.pumpAndSettle();
      // The Admin Panel's "View Agent Dashboard" button proves
      // the panel is showing.
      expect(find.byKey(const ValueKey('viewAgentDashboardButton')),
          findsOneWidget);
    });
  });

  group('AgentDashboardScreen listing form', () {
    testWidgets('sell price above the reference is accepted, no margin error',
        (tester) async {
      final listings = FakeListingsStore();
      await _pump(
          tester,
          _wrap(AgentDashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent'),
              listings: listings,
              orders: FakeOrdersService()));
      await tester.tap(find.byKey(const ValueKey('newListingButton')));
      await tester.pumpAndSettle();
      // Sell 6,000 is ABOVE the demo reference sell (4,480) — the
      // dashboard form must accept it with no error (Gary's key
      // demand: agents set their own prices, no margin limit).
      await tester.tap(find.text('Fixed'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('listingSellPriceField')), '6000');
      await tester.enterText(
          find.byKey(const ValueKey('listingBuyPriceField')), '5253');
      await tester.enterText(
          find.byKey(const ValueKey('listingMinAmountField')), '10');
      await tester.enterText(
          find.byKey(const ValueKey('listingMaxAmountField')), '1000');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('saveListingButton')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Margin'), findsNothing);
      expect(listings.added.length, 1);
      expect(listings.added.single.sellPrice, 6000);
      expect(listings.added.single.buyPrice, 5253);
    });

    testWidgets('listing form sheet has a close button that dismisses it',
        (tester) async {
      final listings = FakeListingsStore();
      await _pump(
          tester,
          _wrap(AgentDashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent'),
              listings: listings,
              orders: FakeOrdersService()));
      await tester.tap(find.byKey(const ValueKey('newListingButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('listingFormCloseButton')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('listingFormCloseButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('listingSellPriceField')),
          findsNothing);
      expect(listings.added, isEmpty);
    });

    testWidgets('admin can open the dashboard and create a listing',
        (tester) async {
      final listings = FakeListingsStore();
      await _pump(
          tester,
          _wrap(AgentDashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(
                  signedIn: true, role: 'admin', admin: true),
              listings: listings,
              orders: FakeOrdersService()));
      // The admin is not locked out of the agent dashboard.
      expect(find.byKey(const ValueKey('newListingButton')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('newListingButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fixed'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('listingSellPriceField')), '6000');
      await tester.enterText(
          find.byKey(const ValueKey('listingBuyPriceField')), '5253');
      await tester.enterText(
          find.byKey(const ValueKey('listingMinAmountField')), '10');
      await tester.enterText(
          find.byKey(const ValueKey('listingMaxAmountField')), '1000');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('saveListingButton')));
      await tester.pumpAndSettle();
      expect(listings.added.length, 1);
      expect(listings.added.single.sellPrice, 6000);
      expect(listings.added.single.buyPrice, 5253);
    });
  });

  group('AgentDashboardScreen My Listings load', () {
    // Regression tests for the 2026-12-06 bug: the My Listings
    // query needed a composite index that never existed, and the
    // error reached the UI as "Something went wrong" on every
    // view. These pump the real dashboard over a real
    // ListingsStore backed by a fake Firestore.
    final createdAt = DateTime.utc(2026, 12, 6, 12, 0, 0);
    Listing listing({
      required String id,
      required String currency,
      required double sell,
      required double buy,
      required DateTime createdAt,
    }) =>
        Listing(
          id: id,
          agentId: 'agent-uid',
          agentName: 'Test Agent',
          currency: currency,
          sellPrice: sell,
          buyPrice: buy,
          minAmount: 10,
          maxAmount: 1000,
          createdAt: createdAt,
        );

    testWidgets('a failing My Listings query shows the empty state, '
        'not the error', (tester) async {
      final store = ListingsStore(
        service: ListingsService(
          firestore: _FakeListingsFirestore(
            error: Exception('The query requires an index.'),
          ),
        ),
      );
      addTearDown(store.dispose);
      await _pump(
          tester,
          _wrap(AgentDashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent'),
              listings: store,
              orders: FakeOrdersService()));
      expect(find.text(_l10n('noMyListings')), findsOneWidget);
      expect(find.text(_l10n('somethingWentWrong')), findsNothing);
    });

    testWidgets('listings show newest-first', (tester) async {
      final older = listing(
          id: 'listing-old',
          currency: 'USD',
          sell: 5348,
          buy: 5231,
          createdAt: createdAt);
      final newer = listing(
          id: 'listing-new',
          currency: 'THB',
          sell: 630,
          buy: 640,
          createdAt: createdAt.add(const Duration(hours: 2)));
      final store = ListingsStore(
        service: ListingsService(
          firestore: _FakeListingsFirestore(listings: [older, newer]),
        ),
      );
      addTearDown(store.dispose);
      await _pump(
          tester,
          _wrap(AgentDashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent'),
              listings: store,
              orders: FakeOrdersService()));
      final newerTop = tester.getTopLeft(
          find.byKey(const ValueKey('myListing_listing-new'))).dy;
      final olderTop = tester.getTopLeft(
          find.byKey(const ValueKey('myListing_listing-old'))).dy;
      expect(newerTop, lessThan(olderTop));
    });
  });

  group('AgentDashboardScreen back button (pushed vs embedded)', () {
    // Pushed usage: a home screen with a button that pushes the
    // dashboard as a route, exactly like the Admin Panel "View
    // Agent Dashboard" button. (The Marketplace button was removed
    // 2026-12-07 — Profile is the entry point there.)
    Widget pushed({required FakeAuthService auth}) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ListingsStore>.value(
              value: FakeListingsStore()),
          Provider<OrdersService>.value(value: FakeOrdersService()),
          ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const ValueKey('openDashboardButton'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AgentDashboardScreen(
                          l10n: _l10n,
                          showAppBar: true,
                          myanmar: false,
                          onLanguageChanged: (_) {}),
                    ),
                  ),
                  child: const Text('Open dashboard'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('pushed dashboard shows a back button that pops the route',
        (tester) async {
      await _pump(
          tester,
          pushed(auth: FakeAuthService(signedIn: true, role: 'agent')));
      await tester.tap(find.byKey(const ValueKey('openDashboardButton')));
      await tester.pumpAndSettle();
      // Shared TpAppBar (TrustPay + language + bell) with the
      // blue back arrow; the screen title appears once, as the
      // in-content header (the AppBar keeps the TrustPay brand).
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text(_l10n('agentDashboard')), findsOneWidget);
      expect(find.byKey(const ValueKey('newListingButton')), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      // Popped back to the home screen.
      expect(find.byKey(const ValueKey('openDashboardButton')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('newListingButton')), findsNothing);
    });

    testWidgets('embedded dashboard shows no back button and no AppBar',
        (tester) async {
      // showAppBar false (the embedded variant — the Agent tab
      // that used it is gone, but the widget still supports it).
      await _pump(
          tester,
          _wrap(AgentDashboardScreen(l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: true, role: 'agent'),
              listings: FakeListingsStore(),
              orders: FakeOrdersService()));
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      // The in-content title is still the embedded header.
      expect(find.text(_l10n('agentDashboard')), findsOneWidget);
      expect(find.byKey(const ValueKey('newListingButton')), findsOneWidget);
    });
  });
  group('Order visibility: agent/admin rows open the escrow chat', () {
    Order testOrder({String id = 'o1', String agentId = 'agent-1'}) =>
        Order(
          listing: Listing(
            id: 'l1',
            agentId: agentId,
            agentName: 'Test Agent',
            currency: 'USD',
            sellPrice: 5359,
            buyPrice: 5253,
            minAmount: 10,
            maxAmount: 1000,
            createdAt: DateTime.utc(2026, 12, 14),
          ),
          direction: 'buy',
          amount: 10,
          payMmk: 54126,
          id: id,
          buyerId: 'buyer-1',
          agentId: agentId,
        );

    testWidgets('agent incoming order row tap opens escrow chat',
        (tester) async {
      final orders = FakeOrdersService()..agentOrders = [testOrder()];
      await _pump(
          tester,
          _wrap(
              AgentDashboardScreen(
                  l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(
                  signedIn: true, role: 'agent', uidValue: 'agent-1'),
              listings: FakeListingsStore(),
              orders: orders));
      final row = find.byKey(const ValueKey('incomingOrder_o1'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text(_l10n('chatEscrow')), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
    });

    testWidgets('admin Open Orders row tap opens escrow chat',
        (tester) async {
      final orders = FakeOrdersService()..allOrders = [testOrder()];
      await _pump(
          tester,
          _wrap(
              DashboardScreen(
                  l10n: _l10n, myanmar: false, onLanguageChanged: (_) {}),
              auth: FakeAuthService(
                  signedIn: true,
                  role: 'admin',
                  admin: true,
                  uidValue: 'admin-1'),
              apps: FakeApplicationsService(),
              listings: FakeListingsStore(),
              orders: orders));
      expect(find.text(_l10n('openOrders')), findsOneWidget);
      final row = find.byKey(const ValueKey('adminOrder_o1'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text(_l10n('chatEscrow')), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
    });

    testWidgets('marketplace: signed-out tap is gated with a message',
        (tester) async {
      final listings = FakeListingsStore()
        ..mine = [testOrder().listing];
      await _pump(
          tester,
          _wrap(
              MarketplaceScreen(
                  l10n: _l10n,
                  onOpenEscrow: (_) {},
                  myanmar: false,
                  onLanguageChanged: (_) {}),
              auth: FakeAuthService(signedIn: false),
              listings: listings));
      await tester.tap(find.byKey(const ValueKey('agentRow_l1')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n('signInToOrder')), findsOneWidget);
      expect(find.byKey(const ValueKey('orderConfirmButton')),
          findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('marketplace: own listing tap is gated with a message',
        (tester) async {
      final listings = FakeListingsStore()
        ..mine = [testOrder().listing];
      await _pump(
          tester,
          _wrap(
              MarketplaceScreen(
                  l10n: _l10n,
                  onOpenEscrow: (_) {},
                  myanmar: false,
                  onLanguageChanged: (_) {}),
              auth: FakeAuthService(
                  signedIn: true, role: 'agent', uidValue: 'agent-1'),
              listings: listings));
      await tester.tap(find.byKey(const ValueKey('agentRow_l1')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n('cannotOrderOwnListing')), findsOneWidget);
      expect(find.byKey(const ValueKey('orderConfirmButton')),
          findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  });

}

// Fakes for the My Listings load tests. The fake query serves a
// canned snapshot (or a canned error) and throws a StateError if
// orderBy is ever called — the service must never call it, because
// no composite index exists for (agentId, createdAt) or
// (active, createdAt) in the monad project.
// ignore: subtype_of_sealed_class
class _FakeListingsDoc extends Fake
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeListingsDoc(this._listing);
  final Listing _listing;
  @override
  String get id => _listing.id;
  @override
  // Simulate the server resolving serverTimestamp() writes.
  Map<String, dynamic> data() => _listing.toMap()
    ..['createdAt'] = Timestamp.fromDate(_listing.createdAt)
    ..['updatedAt'] = Timestamp.fromDate(_listing.createdAt);
}

// ignore: subtype_of_sealed_class
class _FakeListingsSnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _FakeListingsSnapshot(this._listings);
  final List<Listing> _listings;
  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs =>
      _listings.map(_FakeListingsDoc.new).toList();
}

// ignore: subtype_of_sealed_class, must_be_immutable
class _FakeListingsQuery extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _FakeListingsQuery({List<Listing>? listings, Object? error})
      : _listings = listings ?? const [],
        _error = error;

  final List<Listing> _listings;
  final Object? _error;

  /// Stream cap from stream_limits.dart; snapshots truncate.
  int? limitValue;

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) {
    return this;
  }

  @override
  Query<Map<String, dynamic>> orderBy(Object field,
      {bool descending = false}) {
    throw StateError(
        'orderBy must not be called — no composite index exists for '
        'this query');
  }

  @override
  Query<Map<String, dynamic>> limit(int limit) {
    limitValue = limit;
    return this;
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    if (_error != null) {
      return Stream<QuerySnapshot<Map<String, dynamic>>>.error(_error);
    }
    final cap = limitValue;
    return Stream.value(_FakeListingsSnapshot(
        cap == null ? _listings : _listings.take(cap).toList()));
  }
}

class _FakeListingsFirestore extends Fake implements FirebaseFirestore {
  _FakeListingsFirestore({List<Listing>? listings, Object? error})
      : query = _FakeListingsQuery(listings: listings, error: error);

  final _FakeListingsQuery query;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      query;
}
