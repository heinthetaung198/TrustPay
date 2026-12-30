// Privacy/Terms screens + Firestore stream caps
// (audit 2026-12-20). Legal content must stay accurate to
// the escrow model; every collection stream must carry the
// limit from stream_limits.dart. The fake Firestore below
// records where/orderBy/limit and emulates Firestore
// ordering + limit, so caps are proven behaviourally
// (newest 100 orders, latest 200 chat messages), not by
// reading source.

import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/screens/legal_screen.dart';
import 'package:trustpay/screens/profile_screen.dart';
import 'package:trustpay/services/account_listings_service.dart';
import 'package:trustpay/services/admin_queues_service.dart';
import 'package:trustpay/services/applications_service.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/chat_service.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/services/stream_limits.dart';
import 'package:trustpay/widgets.dart';

/// Real fonts so Myanmar measures like on a phone (same
/// pattern as profile_menu_test.dart; loaded once).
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
  _FakeAuthService({this.signedIn = false});
  bool signedIn;
  @override
  User? get currentUser => null;
  @override
  String? get uid => signedIn ? 'test-uid' : null;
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

const _en = L10n(false);
const _my = L10n(true);

Widget _wrap(Widget child, {_FakeAuthService? auth}) {
  final app =
      MaterialApp(theme: TpTheme.light(), home: Scaffold(body: child));
  if (auth == null) return app;
  return MultiProvider(
    providers: [ChangeNotifierProvider<AuthService>.value(value: auth)],
    child: app,
  );
}

/// 390px phone width, tall enough to build the whole legal
/// ListView (below-fold cards assert without scrolling).
Future<void> _pumpTall(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(390, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  group('Privacy Policy screen', () {
    testWidgets('English: data, retention, deletion via Admin',
        (tester) async {
      await _pumpTall(
          tester,
          _wrap(PrivacyScreen(
              l10n: _en, myanmar: false, onLanguageChanged: (_) {})));
      expect(find.text(_en('privacyPolicy')), findsWidgets);
      expect(find.text(_en('privacyUpdated')), findsOneWidget);
      for (final key in [
        'pvWhatBody',
        'pvCollectBody',
        'pvUseBody',
        'pvRetentionBody',
        'pvDeleteBody',
        'pvContactBody',
      ]) {
        expect(find.text(_en(key)), findsOneWidget, reason: key);
      }
      // The collected-data list names the real sources.
      final collect = _en('pvCollectBody');
      for (final word in [
        'Google',
        'Orders',
        'Chat',
        'push-notification token',
        'Telegram',
        'OTP',
      ]) {
        expect(collect, contains(word), reason: word);
      }
      expect(_en('pvDeleteBody'), contains('message Admin'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Myanmar renders at 390px without overflow',
        (tester) async {
      await _pumpTall(
          tester,
          _wrap(PrivacyScreen(
              l10n: _my, myanmar: true, onLanguageChanged: (_) {})));
      expect(find.text(_my('privacyPolicy')), findsWidgets);
      expect(find.text(_my('pvCollectBody')), findsOneWidget);
      expect(find.text(_my('pvDeleteBody')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Terms of Use screen', () {
    testWidgets('English: escrow, 1% fee, expiry, dispute, OTP',
        (tester) async {
      await _pumpTall(
          tester,
          _wrap(TermsScreen(
              l10n: _en, myanmar: false, onLanguageChanged: (_) {})));
      expect(find.text(_en('termsOfUse')), findsWidgets);
      for (final key in [
        'tmEscrowBody',
        'tmFeeBody',
        'tmExpiryBody',
        'tmDisputeBody',
        'tmAccountBody',
        'tmRulesBody',
        'tmContactBody',
      ]) {
        expect(find.text(_en(key)), findsOneWidget, reason: key);
      }
      expect(_en('tmFeeBody'), contains('1%'));
      expect(_en('tmExpiryBody'), contains('30 minutes'));
      expect(_en('tmExpiryBody'), contains('2 hours'));
      expect(_en('tmExpiryBody'), contains('does NOT auto-cancel'));
      expect(_en('tmRulesBody'), contains('OTP'));
      expect(_en('tmEscrowBody'), contains('do NOT pay'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Myanmar renders at 390px without overflow',
        (tester) async {
      await _pumpTall(
          tester,
          _wrap(TermsScreen(
              l10n: _my, myanmar: true, onLanguageChanged: (_) {})));
      expect(find.text(_my('termsOfUse')), findsWidgets);
      expect(find.text(_my('tmEscrowBody')), findsOneWidget);
      expect(_my('tmExpiryBody'), contains('မိနစ် ၃၀'));
      expect(tester.takeException(), isNull);
    });
  });

  group('Profile links', () {
    testWidgets('signed out: sign-in footer links open both screens',
        (tester) async {
      await _pumpTall(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _en,
                  onOpenOrders: () {},
                  onLanguageChanged: (_) {}),
              auth: _FakeAuthService()));
      expect(find.byKey(const ValueKey('signInPrivacyLink')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey('signInTermsLink')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('signInPrivacyLink')));
      await tester.pumpAndSettle();
      expect(find.text(_en('pvWhatBody')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('signInTermsLink')));
      await tester.pumpAndSettle();
      expect(find.text(_en('tmEscrowBody')), findsOneWidget);
    });

    testWidgets('menu lists Privacy and Terms (signed in too)',
        (tester) async {
      await _pumpTall(
          tester,
          _wrap(
              ProfileScreen(
                  l10n: _en,
                  onOpenOrders: () {},
                  onLanguageChanged: (_) {}),
              auth: _FakeAuthService(signedIn: true)));
      // No sign-in footer when signed in; menu rows remain.
      expect(find.byKey(const ValueKey('signInPrivacyLink')), findsNothing);
      expect(find.text(_en('privacyPolicy')), findsOneWidget);
      expect(find.text(_en('termsOfUse')), findsOneWidget);
      await tester.tap(find.text(_en('termsOfUse')));
      await tester.pumpAndSettle();
      expect(find.text(_en('tmFeeBody')), findsOneWidget);
    });
  });

  group('stream caps (stream_limits.dart)', () {
    final base = DateTime.utc(2026, 12, 20);
    List<Map<String, dynamic>> docs(int n,
            [Map<String, dynamic> Function(int i)? extra]) =>
        [
          for (var i = 0; i < n; i++)
            {
              'createdAt': Timestamp.fromDate(
                  base.add(Duration(minutes: i))),
              ...?extra?.call(i),
            }
        ];

    test('cap values stay in the documented 50-200 range', () {
      for (final cap in [
        kPublicListingsLimit,
        kMyListingsLimit,
        kAccountListingsLimit,
        kMyAccountListingsLimit,
        kOrdersLimit,
        kPendingApplicationsLimit,
        kAdminQueueLimit,
        kApprovedAgentsLimit,
        kPingLookupLimit,
      ]) {
        expect(cap, inInclusiveRange(50, 100));
      }
      expect(kChatMessagesLimit, 200);
    });

    test('orders: newest 100 only, limit on the query', () async {
      final fake = _FakeFirestore({'orders': docs(150)});
      final service = OrdersService(firestore: fake);
      final orders = await service.watchAllOrders().first;
      expect(orders.length, kOrdersLimit);
      // Newest first: doc 149 first, doc 50 last.
      expect(orders.first.id, 'doc149');
      expect(orders.last.id, 'doc50');
      expect(fake['orders'].limitValue, kOrdersLimit);
      expect(fake['orders'].orderDescending, isTrue);
    });

    test('buyer orders carry the same cap + uid filter', () async {
      final fake = _FakeFirestore({'orders': docs(3)});
      final service = OrdersService(firestore: fake);
      await service.watchOrdersForBuyer('buyer-1').first;
      expect(fake['orders'].whereFields, ['buyerId']);
      expect(fake['orders'].limitValue, kOrdersLimit);
    });

    test('chat: latest 200 messages, oldest first', () async {
      final fake = _FakeFirestore({
        'messages': docs(250, (i) => {
              'text': 'msg$i',
              'senderId': 'buyer-1',
              'senderRole': 'buyer',
              'senderName': 'Buyer',
              'isSystem': false,
            }),
      });
      final service = ChatService(firestore: fake);
      final messages = await service.watchMessages('order-1').first;
      expect(messages.length, kChatMessagesLimit);
      // The cap drops the OLDEST 50, never the recent ones.
      expect(messages.first.text, 'msg50');
      expect(messages.last.text, 'msg249');
      expect(fake['messages'].limitValue, kChatMessagesLimit);
      expect(fake['messages'].orderDescending, isTrue);
    });

    test('admin queues are capped', () async {
      final fake = _FakeFirestore({
        'reports': docs(150, (i) => {'listingId': 'l$i'}),
        'orderFlags': docs(150, (i) => {'orderId': 'o$i'}),
      });
      final service = FirestoreAdminQueuesService(firestore: fake);
      expect((await service.watchReports().first).length,
          kAdminQueueLimit);
      expect((await service.watchOrderFlags().first).length,
          kAdminQueueLimit);
      expect(fake['reports'].limitValue, kAdminQueueLimit);
      expect(fake['orderFlags'].limitValue, kAdminQueueLimit);
    });

    test('pending applications capped, newest first', () async {
      final fake = _FakeFirestore({
        'agentApplications': docs(150, (i) => {
              'applicantId': 'u$i',
              'name': 'Agent $i',
              'contact': 'x',
              'currencies': ['USD'],
              'status': 'pending',
            }),
      });
      final service = ApplicationsService(firestore: fake);
      final apps = await service.watchPendingApplications().first;
      expect(apps.length, kPendingApplicationsLimit);
      expect(apps.first.applicantId, 'doc149'); // doc id wins
      expect(fake['agentApplications'].limitValue,
          kPendingApplicationsLimit);
    });

    test('account listings capped (active + mine)', () async {
      Map<String, dynamic> listing(int i) => {
            'sellerId': 'seller-1',
            'sellerName': 'Seller',
            'category': 'game',
            'platform': 'Game',
            'title': 'Account $i',
            'description': 'd',
            'priceMmk': 1000,
            'status': 'active',
          };
      final fake =
          _FakeFirestore({'accountListings': docs(150, listing)});
      final service = FirestoreAccountListingsService(firestore: fake);
      final active = await service.watchActive('game').first;
      expect(active.length, kAccountListingsLimit);
      expect(fake['accountListings'].limitValue, kAccountListingsLimit);

      final fake2 =
          _FakeFirestore({'accountListings': docs(80, listing)});
      final service2 =
          FirestoreAccountListingsService(firestore: fake2);
      final mine = await service2.watchMine('seller-1').first;
      expect(mine.length, kMyAccountListingsLimit);
      expect(fake2['accountListings'].limitValue,
          kMyAccountListingsLimit);
    });

    test('ping cooldown lookup is capped', () async {
      final fake = _FakeFirestore({'pings': const []});
      final service = OrdersService(
          firestore: fake, authService: _UidAuthService());
      expect(await service.sendPing('order-1'), 'sent');
      expect(fake['pings'].whereFields, ['orderId']);
      expect(fake['pings'].limitValue, kPingLookupLimit);
    });
  });
}

/// AuthService with a uid and no Firebase (sendPing only
/// reads uid/isAdmin).
class _UidAuthService extends AuthService {
  @override
  String? get uid => 'buyer-1';
  @override
  bool get isAdmin => false;
}

// --- Recording fake Firestore ---------------------------------
// Emulates where (recorded only), orderBy on a Timestamp
// field, and limit (truncate). Enough to prove the caps.
// Subcollections (chats/{id}/messages) resolve to the seeded
// top-level fake of the same name, so 'messages' above is
// what ChatService reads.

class _FakeFirestore extends Fake implements FirebaseFirestore {
  _FakeFirestore(this._data);

  final Map<String, List<Map<String, dynamic>>> _data;
  final Map<String, _FakeCollection> _collections = {};

  _FakeCollection operator [](String name) => _get(name);

  _FakeCollection _get(String name) => _collections.putIfAbsent(
      name,
      () => _FakeCollection(_data[name] ?? const [],
          resolveSub: _get));

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _get(path);
}

// ignore: subtype_of_sealed_class
class _FakeDoc extends Fake
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeDoc(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;
  @override
  Map<String, dynamic> data() => _data;
}

// ignore: subtype_of_sealed_class
class _FakeSnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _FakeSnapshot(this.docs);
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
}

// ignore: subtype_of_sealed_class, must_be_immutable
class _FakeCollection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollection(this._docs, {this.resolveSub});

  final List<Map<String, dynamic>> _docs;
  final _FakeCollection Function(String path)? resolveSub;

  final List<Object> whereFields = [];
  Object? orderField;
  bool orderDescending = false;
  int? limitValue;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _result() {
    var indexed = [
      for (var i = 0; i < _docs.length; i++) _FakeDoc('doc$i', _docs[i]),
    ];
    final field = orderField;
    if (field != null) {
      indexed.sort((a, b) {
        final av = a.data()[field];
        final bv = b.data()[field];
        final cmp = (av is Timestamp && bv is Timestamp)
            ? av.compareTo(bv)
            : 0;
        return orderDescending ? -cmp : cmp;
      });
    }
    final cap = limitValue;
    if (cap != null && indexed.length > cap) {
      indexed = indexed.sublist(0, cap);
    }
    return indexed;
  }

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
    whereFields.add(field);
    return this;
  }

  @override
  Query<Map<String, dynamic>> orderBy(Object field,
      {bool descending = false}) {
    orderField = field;
    orderDescending = descending;
    return this;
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
  }) =>
      Stream.value(_FakeSnapshot(_result()));

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get(
          [GetOptions? options]) async =>
      _FakeSnapshot(_result());

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _FakeDocRef(resolveSub);

  @override
  Future<DocumentReference<Map<String, dynamic>>> add(
          Map<String, dynamic> data) async =>
      _FakeDocRef(resolveSub);
}

// ignore: subtype_of_sealed_class
class _FakeDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(this.resolveSub);
  final _FakeCollection Function(String path)? resolveSub;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      resolveSub?.call(path) ?? _FakeCollection(const []);
}
