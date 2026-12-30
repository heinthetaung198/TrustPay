// Display-name editing (Gary 2026-12-22): agents showed the
// email-derived Google name with no way to change it. Covers
// validation (2-40, trim/collapse, reserved screen), the
// Profile pencil + dialog flow (error stays in dialog,
// success snackbar + header rename, failure visible), live
// language in the dialog, and 390px Myanmar goldens for the
// dialog and a Marketplace row carrying the new name.

import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/language_scope.dart';
import 'package:trustpay/name_screening.dart';
import 'package:trustpay/rates_store.dart';
import 'package:trustpay/screens/marketplace_screen.dart';
import 'package:trustpay/screens/profile_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/display_name_service.dart';
import 'package:trustpay/services/listings_store.dart';
import 'package:trustpay/widgets.dart';

/// Real fonts so Myanmar measures like a phone. Loaded ONCE in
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
  _FakeAuth({this.signedIn = true, this.role = 'agent', this.name});

  bool signedIn;
  String role;
  String? name;

  @override
  User? get currentUser => null; // firebase_auth User has no ctor.
  @override
  String? get uid => signedIn ? 'agent-uid' : null;
  @override
  Stream<User?> get authStateChanges => Stream.value(null);
  @override
  Future<void> signInWithGoogle() async {}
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
  bool get currentVerified => true;
  @override
  String? get currentDisplayName => name;
  @override
  String? get currentIntent => 'user';
  @override
  bool get intentLoaded => true;
  @override
  Future<void> saveIntent(String intent) async {}

  void rename(String newName) {
    name = newName;
    notifyListeners();
  }
}

/// Records saves; on success mirrors the real flow (users doc
/// stream updates AuthService.currentDisplayName + notifies).
class _FakeDisplayNameService implements DisplayNameService {
  _FakeDisplayNameService(this.auth);

  final _FakeAuth auth;
  final List<({String uid, String name})> saves = [];
  bool fail = false;

  @override
  Future<void> updateDisplayName({
    required String uid,
    required String name,
  }) async {
    if (fail) throw StateError('permission-denied');
    saves.add((uid: uid, name: name));
    auth.rename(normalizeEditedDisplayName(name));
  }
}

class _FakeListingsStore extends ChangeNotifier implements ListingsStore {
  _FakeListingsStore(this.mine);
  final List<Listing> mine;

  @override
  List<Listing> get listings => List.unmodifiable(mine);
  @override
  Future<void> addListing(Listing listing) async {}
  @override
  Future<void> updateListing(Listing listing) async {}
  @override
  Future<void> setListingActive(String id, bool active) async {}
  @override
  Stream<List<Listing>> watchMyListings(String uid) => Stream.value(mine);
}

Widget _profileApp({
  required _FakeAuth auth,
  required _FakeDisplayNameService svc,
  bool myanmar = false,
  ValueNotifier<bool>? language,
}) {
  final l10n = L10n(myanmar);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(value: auth),
      Provider<DisplayNameService>.value(value: svc),
    ],
    child: MaterialApp(
      theme: TpTheme.light(),
      builder: language == null
          ? null
          : (context, child) => ValueListenableBuilder<bool>(
              valueListenable: language,
              builder: (_, my, __) => LanguageScope(myanmar: my, child: child!),
            ),
      home: Scaffold(
        body: ProfileScreen(
          l10n: l10n,
          onOpenOrders: () {},
          onLanguageChanged: (_) {},
        ),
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
  setUpAll(() async {
    await _loadFonts();
  });

  group('validateEditedDisplayName', () {
    test('accepts normal EN/Myanmar names, trims + collapses', () {
      expect(validateEditedDisplayName('Shwe Money'), isNull);
      expect(validateEditedDisplayName('  Shwe   Money  '), isNull);
      expect(validateEditedDisplayName('ရွှေငွေ လဲလှယ်ရေး'), isNull);
      expect(
        normalizeEditedDisplayName('  Shwe\t Money\n Exchange '),
        'Shwe Money Exchange',
      );
    });

    test('rejects too short / too long after normalization', () {
      expect(validateEditedDisplayName(''), DisplayNameError.tooShort);
      expect(validateEditedDisplayName('  a '), DisplayNameError.tooShort);
      expect(validateEditedDisplayName('ab'), isNull);
      expect(validateEditedDisplayName('a' * 40), isNull);
      expect(validateEditedDisplayName('a' * 41), DisplayNameError.tooLong);
      // Padding does not count toward the bound.
      expect(validateEditedDisplayName('  ${'a' * 40}  '), isNull);
    });

    test('rejects reserved / impersonation / email-shaped names', () {
      for (final name in [
        'Admin Gary',
        'Gary',
        'TrustPay Official',
        'Adm1n',
        'Аdmin', // Cyrillic А
        'Escrow Support',
        'KPay Agent',
        'someone@example.com',
        'www.example.com',
        'အက်ဒမင်',
      ]) {
        expect(
          validateEditedDisplayName(name),
          DisplayNameError.reserved,
          reason: name,
        );
      }
    });

    test('service re-validates before touching Firestore', () async {
      final svc = FirestoreDisplayNameService();
      await expectLater(
        svc.updateDisplayName(uid: 'u1', name: 'Admin Gary'),
        throwsArgumentError,
      );
      // A valid name gets past validation (then Firestore is
      // unavailable in tests — StateError, not ArgumentError).
      await expectLater(
        svc.updateDisplayName(uid: 'u1', name: 'Shwe Money'),
        throwsStateError,
      );
    });
  });

  group('Profile edit-name', () {
    testWidgets('pencil opens dialog prefilled; save renames + snackbar', (
      tester,
    ) async {
      final auth = _FakeAuth(name: 'aungmin198');
      final svc = _FakeDisplayNameService(auth);
      await _pump390(tester, _profileApp(auth: auth, svc: svc));
      expect(find.text('aungmin198'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('editNameButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('editNameDialog')), findsOneWidget);
      expect(find.text('aungmin198'), findsWidgets);

      await tester.enterText(
        find.byKey(const ValueKey('editNameField')),
        '  Shwe   Money  ',
      );
      await tester.tap(find.byKey(const ValueKey('editNameSaveButton')));
      await tester.pumpAndSettle();

      expect(svc.saves, [(uid: 'agent-uid', name: '  Shwe   Money  ')]);
      expect(find.byKey(const ValueKey('editNameDialog')), findsNothing);
      expect(find.text(const L10n(false)('nameUpdated')), findsOneWidget);
      // Header shows the normalized new name.
      expect(find.text('Shwe Money'), findsOneWidget);
    });

    testWidgets('reserved + too-short names error inside the dialog', (
      tester,
    ) async {
      final auth = _FakeAuth(name: 'aungmin198');
      final svc = _FakeDisplayNameService(auth);
      await _pump390(tester, _profileApp(auth: auth, svc: svc));
      await tester.tap(find.byKey(const ValueKey('editNameButton')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('editNameField')),
        'Admin Gary',
      );
      await tester.tap(find.byKey(const ValueKey('editNameSaveButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('editNameDialog')), findsOneWidget);
      expect(find.text(const L10n(false)('nameNotAllowed')), findsOneWidget);
      expect(svc.saves, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('editNameField')), 'a');
      await tester.tap(find.byKey(const ValueKey('editNameSaveButton')));
      await tester.pumpAndSettle();
      expect(find.text(const L10n(false)('nameTooShort')), findsOneWidget);
      expect(svc.saves, isEmpty);
    });

    testWidgets('failed save stays open with visible error', (tester) async {
      final auth = _FakeAuth(name: 'aungmin198');
      final svc = _FakeDisplayNameService(auth)..fail = true;
      await _pump390(tester, _profileApp(auth: auth, svc: svc));
      await tester.tap(find.byKey(const ValueKey('editNameButton')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('editNameField')),
        'Shwe Money',
      );
      await tester.tap(find.byKey(const ValueKey('editNameSaveButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('editNameDialog')), findsOneWidget);
      expect(find.text(const L10n(false)('nameUpdateFailed')), findsOneWidget);
    });

    testWidgets('no pencil when signed out', (tester) async {
      final auth = _FakeAuth(signedIn: false);
      final svc = _FakeDisplayNameService(auth);
      await _pump390(tester, _profileApp(auth: auth, svc: svc));
      expect(find.byKey(const ValueKey('editNameButton')), findsNothing);
    });

    testWidgets('dialog language switches live', (tester) async {
      final auth = _FakeAuth(name: 'aungmin198');
      final svc = _FakeDisplayNameService(auth);
      final language = ValueNotifier<bool>(false);
      await _pump390(
        tester,
        _profileApp(auth: auth, svc: svc, language: language),
      );
      await tester.tap(find.byKey(const ValueKey('editNameButton')));
      await tester.pumpAndSettle();
      expect(find.text(const L10n(false)('editName')), findsOneWidget);

      language.value = true;
      await tester.pumpAndSettle();
      expect(find.text(const L10n(true)('editName')), findsOneWidget);
      expect(find.text(const L10n(true)('save')), findsOneWidget);
      // Dialog stayed open, typed/prefilled text intact.
      expect(find.byKey(const ValueKey('editNameDialog')), findsOneWidget);
    });

    testWidgets('Myanmar dialog golden 390', (tester) async {
      final auth = _FakeAuth(name: 'aungmin198');
      final svc = _FakeDisplayNameService(auth);
      await _pump390(tester, _profileApp(auth: auth, svc: svc, myanmar: true));
      await tester.tap(find.byKey(const ValueKey('editNameButton')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('editNameField')),
        'ရွှေငွေ လဲလှယ်ရေး',
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/profile_edit_name_my_390.png'),
      );
    });
  });

  testWidgets('Marketplace row shows the new name (Myanmar golden 390)', (
    tester,
  ) async {
    final auth = _FakeAuth(role: 'user', name: 'Buyer Bee');
    final store = _FakeListingsStore([
      Listing(
        id: 'usd1',
        agentId: 'agent-uid',
        agentName: 'ရွှေငွေ လဲလှယ်ရေး',
        agentVerified: true,
        currency: 'USD',
        sellPrice: 5430,
        buyPrice: 5330,
        minAmount: 10,
        maxAmount: 1000,
        createdAt: DateTime(2026, 12, 22),
      ),
    ]);
    await _pump390(
      tester,
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ListingsStore>.value(value: store),
          ChangeNotifierProvider<RatesStore>(create: (_) => RatesStore()),
        ],
        child: MaterialApp(
          theme: TpTheme.light(),
          home: Scaffold(
            body: MarketplaceScreen(
              l10n: const L10n(true),
              onOpenEscrow: (_) {},
              myanmar: true,
              onLanguageChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('ရွှေငွေ လဲလှယ်ရေး'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/marketplace_new_name_my_390.png'),
    );
  });
}
