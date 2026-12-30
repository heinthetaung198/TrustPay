// Backend data-layer unit tests — no network, no Firebase.
//
// Covers: model toMap/fromMap round-trips, fee math (UNCHANGED),
// role/admin-gate logic, order-transition validation, and a
// fake-backed ListingsStore. Nothing here initialises Firebase:
// with the Phase 1 placeholder config the services degrade to
// empty/error states instead of throwing, and these tests prove
// that. Pure unit tests — no widgets, so no font loading.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/fcm_service.dart';
import 'package:trustpay/services/listings_service.dart';
import 'package:trustpay/services/listings_store.dart';
import 'package:trustpay/services/orders_service.dart';
import 'package:trustpay/services/stream_limits.dart';

void main() {
  // A fixed date so round-trips compare exactly.
  final createdAt = DateTime.utc(2026, 12, 6, 12, 0, 0);
  Listing usdListing({double sell = 5348, double buy = 5231}) => Listing(
        id: 'listing-1',
        agentId: 'agent-uid',
        agentName: 'Test Agent',
        currency: 'USD',
        sellPrice: sell,
        buyPrice: buy,
        minAmount: 10,
        maxAmount: 1000,
        createdAt: createdAt,
      );

  group('Listing toMap/fromMap', () {
    test('round-trips through Firestore maps', () {
      final listing = usdListing();
      // H1: createdAt/updatedAt are server timestamps, never the
      // client clock — simulate the server resolving them.
      final map = listing.toMap();
      expect(map['createdAt'], isA<FieldValue>());
      expect(map['updatedAt'], isA<FieldValue>());
      map['createdAt'] = Timestamp.fromDate(createdAt);
      map['updatedAt'] = Timestamp.fromDate(createdAt);
      final restored = Listing.fromMap(map, docId: 'listing-1');
      expect(restored.id, 'listing-1');
      expect(restored.agentId, 'agent-uid');
      expect(restored.agentName, 'Test Agent');
      expect(restored.currency, 'USD');
      expect(restored.sellPrice, 5348);
      expect(restored.buyPrice, 5231);
      expect(restored.minAmount, 10);
      expect(restored.maxAmount, 1000);
      // Timestamp.toDate() returns local time: same instant as the
      // UTC fixture, different isUtc flag — compare instants.
      expect(restored.createdAt.millisecondsSinceEpoch,
          createdAt.millisecondsSinceEpoch);
      expect(restored.active, isTrue);
    });

    test('parses an ISO-string createdAt and defaults missing fields',
        () {
      final map = usdListing().toJson()
        ..['createdAt'] = createdAt.toIso8601String()
        ..remove('agentId')
        ..remove('active');
      final restored = Listing.fromMap(map);
      expect(restored.createdAt, createdAt);
      expect(restored.agentId, '');
      expect(restored.active, isTrue);
    });

    test('parses a Firestore Timestamp createdAt', () {
      final map = usdListing().toMap()
        ..['createdAt'] = Timestamp.fromDate(createdAt);
      final restored = Listing.fromMap(map, docId: 'listing-1');
      expect(restored.createdAt.millisecondsSinceEpoch,
          createdAt.millisecondsSinceEpoch);
    });

    test('toJson/fromJson keep working (old local format)', () {
      final listing = usdListing();
      final restored = Listing.fromJson(listing.toJson());
      expect(restored.id, listing.id);
      expect(restored.agentId, 'agent-uid');
      expect(restored.active, isTrue);
      expect(restored.createdAt, createdAt);
    });
  });

  group('Order fee math (UNCHANGED)', () {
    test('Buy 100,000 MMK at 5,348: 99,010 exchanged + 990 fee, '
        'receive 18.51 USD', () {
      final order = Order(
        listing: usdListing(),
        direction: 'buy',
        amount: 0, // derived from the pay, like the order card does
        payMmk: 100000,
      );
      expect(order.exchangeMmk, 99010);
      expect(order.feeMmkValue, 990);
      expect(order.totalMmkValue, 100000);
      expect(order.exchangeMmk + order.feeMmkValue, 100000);
      expect(order.receiveForeign, closeTo(18.51, 0.01));
    });

    test('Buy 54,126 MMK at 5,359: 53,590 exchanged + 536 fee, '
        'receive 10 USD', () {
      final order = Order(
        listing: usdListing(sell: 5359, buy: 5253),
        direction: 'buy',
        amount: 10,
        payMmk: 54126,
      );
      expect(order.exchangeMmk, 53590);
      expect(order.feeMmkValue, 536);
      expect(order.totalMmkValue, 54126);
      expect(order.receiveForeign, closeTo(10.0, 0.001));
    });

    test('Sell 1,000 USD at 5,253: 5,253,000 exchanged, fee 52,530, '
        'net 5,200,470 MMK', () {
      final order = Order(
        listing: usdListing(sell: 5359, buy: 5253),
        direction: 'sell',
        amount: 1000,
      );
      expect(order.exchangeMmk, 5253000);
      expect(order.feeMmkValue, 52530);
      expect(order.totalMmkValue, 5200470);
      expect(order.receiveForeign, 1000);
    });
  });

  group('Order toMap/fromMap', () {
    test('round-trips the money snapshot; snapshot wins on read-back',
        () {
      final order = Order(
        listing: usdListing(),
        direction: 'buy',
        amount: 18.51,
        payMmk: 100000,
        id: 'order-1',
        buyerId: 'buyer-uid',
        agentId: 'agent-uid',
      );
      final map = order.toMap();
      expect(map['status'], 'pending_agent');
      expect(map['price'], 5348);
      expect(map['exchangeMmk'], 99010);
      expect(map['feeMmk'], 990);
      expect(map['totalMmk'], 100000);
      expect(map['buyerId'], 'buyer-uid');

      final restored = Order.fromMap(map, listing: usdListing());
      expect(restored.id, 'order-1');
      expect(restored.buyerId, 'buyer-uid');
      expect(restored.status, 'pending_agent');
      // The stored snapshot is used, not recomputed.
      expect(restored.exchangeMmk, 99010);
      expect(restored.feeMmkValue, 990);
      expect(restored.totalMmkValue, 100000);
    });

    test('rebuilds a minimal listing when the caller has none', () {
      final order = Order(
        listing: usdListing(),
        direction: 'sell',
        amount: 1000,
        buyerId: 'buyer-uid',
      );
      final restored = Order.fromMap(order.toMap());
      expect(restored.listing.agentName, 'Test Agent');
      expect(restored.listing.sellPrice, 5231);
      expect(restored.listing.buyPrice, 5231);
      // Money still comes from the stored snapshot.
      expect(restored.exchangeMmk, 5231000);
      expect(restored.feeMmkValue, 52310);
      expect(restored.totalMmkValue, 5178690);
    });

    test('copyWith attaches the Firestore id and buyer', () {
      final order = Order(listing: usdListing(), direction: 'buy',
          amount: 10, payMmk: 54126);
      final withId = order.copyWith(id: 'order-9', buyerId: 'buyer-uid');
      expect(withId.id, 'order-9');
      expect(withId.buyerId, 'buyer-uid');
      expect(withId.payMmk, 54126);
      expect(withId.exchangeMmk, 53590);
    });
  });

  group('ChatMessage toMap/fromMap', () {
    test('round-trips sender, role and text', () {
      final msg = ChatMessage(
        'Hello, I paid.',
        false,
        '12:00',
        id: 'msg-1',
        senderId: 'buyer-uid',
        senderRole: 'buyer',
        senderName: 'Buyer',
        createdAt: createdAt,
      );
      // H1/C4: toMap stamps a server timestamp and forces
      // isSystem false; simulate the server resolving it.
      final map = msg.toMap();
      expect(map['createdAt'], isA<FieldValue>());
      expect(map['isSystem'], isFalse);
      map['createdAt'] = Timestamp.fromDate(createdAt);
      final restored = ChatMessage.fromMap(map, docId: 'msg-1');
      expect(restored.id, 'msg-1');
      expect(restored.senderId, 'buyer-uid');
      expect(restored.senderRole, 'buyer');
      expect(restored.senderName, 'Buyer');
      expect(restored.text, 'Hello, I paid.');
      // fromMap derives the display time from createdAt (12:00).
      expect(restored.time, '12:00');
      expect(restored.createdAt?.millisecondsSinceEpoch,
          createdAt.millisecondsSinceEpoch);
      expect(restored.isAdmin, isFalse);
    });

    test('admin role maps to the admin flag', () {
      final restored = ChatMessage.fromMap({
        'senderId': 'admin-uid',
        'senderRole': 'admin',
        'senderName': 'Gary',
        'text': 'Confirmed.',
        'createdAt': Timestamp.fromDate(createdAt),
      });
      expect(restored.isAdmin, isTrue);
      expect(restored.time, '12:00');
    });

    test('the old local constructor still works', () {
      const msg = ChatMessage('local only', true, '09:30');
      expect(msg.text, 'local only');
      expect(msg.fromMe, isTrue);
      expect(msg.senderRole, '');
      expect(msg.isSystem, isFalse);
    });
  });

  group('AgentApplication toMap/fromMap', () {
    test('round-trips with a pending status', () {
      final app = AgentApplication(
        applicantId: 'user-uid',
        name: 'Aung',
        contact: '@aung',
        currencies: ['USD', 'THB'],
        createdAt: createdAt,
      );
      final restored = AgentApplication.fromMap(app.toMap(), docId: 'user-uid');
      expect(restored.applicantId, 'user-uid');
      expect(restored.uid, 'user-uid');
      expect(restored.name, 'Aung');
      expect(restored.contact, '@aung');
      expect(restored.currencies, ['USD', 'THB']);
      expect(restored.status, 'pending');
      expect(restored.decidedAt, isNull);
    });
  });

  group('Role / admin gate', () {
    test('the admin email always wins over the stored role', () {
      expect(
        AuthService.roleFor(email: kAdminEmail, docRole: 'user'),
        'admin',
      );
      expect(
        AuthService.roleFor(email: kAdminEmail, docRole: 'agent'),
        'admin',
      );
    });

    test('a non-admin email uses the stored role, defaulting to user',
        () {
      expect(
        AuthService.roleFor(email: 'someone@gmail.com', docRole: 'agent'),
        'agent',
      );
      expect(
        AuthService.roleFor(
            email: 'someone@gmail.com', docRole: 'agent-pending'),
        'agent-pending',
      );
      expect(
        AuthService.roleFor(email: 'someone@gmail.com', docRole: null),
        'user',
      );
      expect(AuthService.roleFor(email: null, docRole: null), 'user');
    });

    test('a fresh AuthService with no Firebase is signed out, role user',
        () async {
      final auth = AuthService();
      expect(auth.isSignedIn, isFalse);
      expect(auth.isAdmin, isFalse);
      expect(auth.currentRole, 'user');
      expect(await auth.roleStream.first, 'user');
      expect(auth.currentUser, isNull);
      auth.dispose();
    });
  });

  group('Order transitions (mirror of firestore.rules)', () {
    const buyer = 'buyer-uid';
    const agent = 'agent-uid';
    const other = 'other-uid';
    bool can(String from, String to, String uid, {bool admin = false}) =>
        OrdersService.canTransition(
          from: from,
          to: to,
          uid: uid,
          buyerId: buyer,
          agentId: agent,
          isAdmin: admin,
        );

    test('the happy path is allowed', () {
      expect(can('pending_payment', 'paid', buyer), isTrue);
      expect(can('paid', 'confirmed', other, admin: true), isTrue);
      expect(can('confirmed', 'agent_sent', agent), isTrue);
      expect(can('agent_sent', 'completed', buyer), isTrue);
    });

    test('cancel and dispute rules', () {
      expect(can('pending_payment', 'cancelled', buyer), isTrue);
      expect(can('pending_payment', 'cancelled', other, admin: true),
          isTrue);
      expect(can('paid', 'cancelled', other, admin: true), isTrue);
      expect(can('paid', 'disputed', agent), isTrue);
      expect(can('confirmed', 'disputed', buyer), isTrue);
      expect(can('agent_sent', 'disputed', buyer), isTrue);
      // Re-audit freeze fix: no dispute before payment.
      expect(can('pending_agent', 'disputed', buyer), isFalse);
      expect(can('pending_payment', 'disputed', buyer), isFalse);
      expect(can('pending_payment', 'disputed', other, admin: true),
          isFalse);
      expect(can('disputed', 'refunded', other, admin: true), isTrue);
      expect(can('disputed', 'completed', other, admin: true), isTrue);
    });

    test('admin close: any open order to completed, admin only', () {
      for (final from in [
        'pending_payment',
        'paid',
        'confirmed',
        'agent_sent',
        'disputed',
      ]) {
        expect(can(from, 'completed', other, admin: true), isTrue,
            reason: from);
        expect(can(from, 'completed', buyer), from == 'agent_sent',
            reason: 'buyer $from');
        expect(can(from, 'completed', agent), isFalse,
            reason: 'agent $from');
      }
      // Terminal states stay terminal even for admin close.
      expect(can('completed', 'completed', other, admin: true), isFalse);
      expect(can('cancelled', 'completed', other, admin: true), isFalse);
      expect(can('refunded', 'completed', other, admin: true), isFalse);
    });

    test('illegal jumps and terminal states are rejected', () {
      // Skipping a step.
      expect(can('pending_payment', 'confirmed', buyer), isFalse);
      expect(can('paid', 'agent_sent', agent), isFalse);
      expect(can('pending_payment', 'completed', buyer), isFalse);
      // Wrong party.
      expect(can('paid', 'confirmed', buyer), isFalse);
      expect(can('confirmed', 'agent_sent', buyer), isFalse);
      expect(can('agent_sent', 'completed', agent), isFalse);
      expect(can('pending_payment', 'paid', agent), isFalse);
      // Terminal states have no outgoing transition, not even admin.
      expect(can('completed', 'paid', buyer), isFalse);
      expect(can('cancelled', 'disputed', buyer), isFalse);
      expect(can('refunded', 'completed', other, admin: true), isFalse);
      // Non-admin cannot resolve a dispute.
      expect(can('disputed', 'refunded', buyer), isFalse);
    });
  });

  group('Listing write rules (mirror of firestore.rules)', () {
    const adminUid = 'admin-uid';
    const agentUid = 'agent-uid';
    const otherUid = 'other-uid';
    Listing adminListing() =>
        usdListing().copyWith(agentId: adminUid, agentName: 'Arnold 77');
    bool create(Listing l,
            {String uid = adminUid, bool agent = false, bool admin = false}) =>
        ListingsService.canCreateListing(
            listing: l, uid: uid, isAgent: agent, isAdmin: admin);
    bool update(Listing existing, Listing updated,
            {String uid = adminUid, bool agent = false, bool admin = false}) =>
        ListingsService.canUpdateListing(
            existing: existing,
            updated: updated,
            uid: uid,
            isAgent: agent,
            isAdmin: admin);
    bool remove(Listing l,
            {String uid = adminUid, bool agent = false, bool admin = false}) =>
        ListingsService.canDeleteListing(
            listing: l, uid: uid, isAgent: agent, isAdmin: admin);

    test('admin can create his own listing', () {
      expect(create(adminListing(), admin: true), isTrue);
    });

    test('admin CANNOT create a listing with another agent\'s agentId',
        () {
      // The listing carries the agent's uid, not the admin's.
      expect(create(usdListing(), admin: true), isFalse);
      expect(
          create(adminListing().copyWith(agentId: otherUid), admin: true),
          isFalse);
    });

    test('admin create is denied with invalid prices/amounts/currency',
        () {
      final base = adminListing();
      expect(create(base.copyWith(sellPrice: 0), admin: true), isFalse);
      expect(create(base.copyWith(buyPrice: -1), admin: true), isFalse);
      expect(create(base.copyWith(minAmount: 0), admin: true), isFalse);
      expect(
          create(base.copyWith(minAmount: 100, maxAmount: 50),
              admin: true),
          isFalse);
      expect(create(base.copyWith(currency: 'EUR'), admin: true), isFalse);
    });

    // Regression (2026-12-13): double.tryParse accepts 'NaN' and
    // 'Infinity'; NaN passes every `<= 0` form check (all NaN
    // comparisons are false) and then fails the rules' `> 0`
    // checks — write rejected, generic snackbar only.
    test('NaN/Infinity prices and amounts are denied', () {
      final base = adminListing();
      expect(create(base.copyWith(sellPrice: double.nan), admin: true),
          isFalse);
      expect(create(base.copyWith(buyPrice: double.infinity), admin: true),
          isFalse);
      expect(create(base.copyWith(minAmount: double.nan), admin: true),
          isFalse);
      expect(
          create(base.copyWith(maxAmount: double.infinity), admin: true),
          isFalse);
    });

    test('parseListingNumber strips commas, rejects non-finite', () {
      expect(ListingsService.parseListingNumber('5,359'), 5359);
      expect(ListingsService.parseListingNumber(' 646.5 '), 646.5);
      expect(ListingsService.parseListingNumber('100,000'), 100000);
      expect(ListingsService.parseListingNumber('NaN'), isNull);
      expect(ListingsService.parseListingNumber('Infinity'), isNull);
      expect(ListingsService.parseListingNumber('-Infinity'), isNull);
      expect(ListingsService.parseListingNumber(''), isNull);
      expect(ListingsService.parseListingNumber('abc'), isNull);
      // Myanmar digits do not parse — the form shows enterNumber
      // instead of submitting a rule-failing payload.
      expect(ListingsService.parseListingNumber('၅၃၅၉'), isNull);
    });

    test('agent can create his own listing, not another agent\'s', () {
      expect(create(usdListing(), uid: agentUid, agent: true), isTrue);
      expect(create(usdListing(), uid: otherUid, agent: true), isFalse);
    });

    test('a plain user cannot create a listing', () {
      expect(
          create(usdListing().copyWith(agentId: otherUid), uid: otherUid),
          isFalse);
      expect(create(usdListing(), uid: agentUid), isFalse);
    });

    test('admin can update his own listing', () {
      final existing = adminListing();
      final updated = existing.copyWith(sellPrice: 6000);
      expect(update(existing, updated, admin: true), isTrue);
    });

    test('admin CANNOT update another agent\'s listing', () {
      final existing = usdListing();
      final updated = existing.copyWith(sellPrice: 6000);
      expect(update(existing, updated, admin: true), isFalse);
    });

    test('admin cannot change agentId or createdAt on update', () {
      final existing = adminListing();
      expect(
          update(existing, existing.copyWith(agentId: otherUid),
              admin: true),
          isFalse);
      expect(
          update(
              existing,
              existing.copyWith(
                  createdAt: createdAt.add(const Duration(days: 1))),
              admin: true),
          isFalse);
    });

    test('admin can delete his own listing, not another agent\'s', () {
      expect(remove(adminListing(), admin: true), isTrue);
      expect(remove(usdListing(), admin: true), isFalse);
    });

    test('agent can update/delete his own listing', () {
      final existing = usdListing();
      expect(
          update(existing, existing.copyWith(buyPrice: 5000),
              uid: agentUid, agent: true),
          isTrue);
      expect(remove(existing, uid: agentUid, agent: true), isTrue);
      expect(remove(existing, uid: otherUid, agent: true), isFalse);
    });
  });

  group('My Listings query (no composite index)', () {
    // Regression test for the 2026-12-06 Agent Dashboard bug: the
    // old query (agentId == uid + orderBy createdAt desc) needed a
    // composite index (agentId, createdAt) that never existed in
    // the monad project, so Firestore rejected it on every view —
    // and try/catch around yield* does NOT catch stream errors
    // (proven by a probe test), so the error reached the
    // StreamBuilder and the dashboard showed "Something went
    // wrong". The fix: single-filter query + in-memory sort +
    // await-for degradation. The fake query below throws if
    // orderBy is ever called, so a regression fails loudly.
    Listing olderListing() => usdListing().copyWith(
          id: 'listing-old',
          createdAt: createdAt,
        );
    Listing newerListing() => usdListing().copyWith(
          id: 'listing-new',
          currency: 'THB',
          sellPrice: 630,
          buyPrice: 640,
          createdAt: createdAt.add(const Duration(hours: 2)),
        );

    test('watchMyListings returns listings newest-first without '
        'calling orderBy', () async {
      final fakeFirestore = _FakeListingsFirestore(
        listings: [olderListing(), newerListing()],
      );
      final service = ListingsService(firestore: fakeFirestore);
      // Docs arrive oldest-first in the snapshot; the service must
      // sort newest-first. If it called orderBy, the fake throws.
      final first = await service.watchMyListings('agent-uid').first;
      expect(first.map((l) => l.id), ['listing-new', 'listing-old']);
      expect(fakeFirestore.query.whereFields, ['agentId']);
      expect(fakeFirestore.query.limitValue, kMyListingsLimit);
    });

    test('watchMyListings degrades to an empty list (not a stream '
        'error) when the query fails', () async {
      final service = ListingsService(
        firestore: _FakeListingsFirestore(
          error: Exception('The query requires an index.'),
        ),
      );
      // Before the fix this stream emitted the error and the
      // dashboard showed "Something went wrong" on every view.
      final first = await service.watchMyListings('agent-uid').first;
      expect(first, isEmpty);
    });

    test('watchPublicListings returns listings newest-first without '
        'calling orderBy', () async {
      final fakeFirestore = _FakeListingsFirestore(
        listings: [olderListing(), newerListing()],
      );
      final service = ListingsService(firestore: fakeFirestore);
      final first = await service.watchPublicListings().first;
      expect(first.map((l) => l.id), ['listing-new', 'listing-old']);
      expect(fakeFirestore.query.whereFields, ['active']);
      expect(fakeFirestore.query.limitValue, kPublicListingsLimit);
    });

    test('watchPublicListings degrades to an empty list when the '
        'query fails', () async {
      final service = ListingsService(
        firestore: _FakeListingsFirestore(
          error: Exception('The query requires an index.'),
        ),
      );
      final first = await service.watchPublicListings().first;
      expect(first, isEmpty);
    });
  });

  group('ListingsStore (fake-backed)', () {
    test('shows injected listings and posts locally without Firebase',
        () async {
      final controller = StreamController<List<Listing>>();
      final store = ListingsStore(listingsStream: controller.stream);
      controller.add([usdListing()]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(store.listings.length, 1);
      expect(store.listings.first.agentName, 'Test Agent');

      // Posting works with no Firebase: optimistic local insert,
      // Firestore failure logged, never thrown — the listing stays
      // visible locally.
      final second = usdListing().copyWith(
        id: 'listing-2',
        agentName: 'Second Agent',
        createdAt: createdAt.add(const Duration(minutes: 1)),
      );
      await store.addListing(second);
      expect(store.listings.length, 2);
      expect(store.listings.first.id, 'listing-2');

      await controller.close();
      store.dispose();
    });

    test('default constructor degrades to empty, never crashes', () {
      final store = ListingsStore();
      expect(store.listings, isEmpty);
      store.dispose();
    });

    test('setListingActive flips the local entry without Firebase',
        () async {
      final store = ListingsStore(
          listingsStream: Stream<List<Listing>>.value([usdListing()]));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await store.setListingActive('listing-1', false);
      expect(store.listings.first.active, isFalse);
      store.dispose();
    });

    // Regression (2026-12-13): agent posts, listing disappears.
    // A Firestore-REJECTED write (rules deny) was swallowed with
    // only a debugPrint: the optimistic entry showed in the
    // Marketplace, never reached My Listings, and vanished on
    // reload with no error anywhere. Now it must roll back and
    // rethrow so the dashboard snackbar fires.
    test('addListing rolls back and rethrows when Firestore '
        'rejects the write', () async {
      final store = ListingsStore(
        service: _RejectingListingsService(),
        listingsStream: const Stream<List<Listing>>.empty(),
      );
      await expectLater(
        store.addListing(usdListing()),
        throwsA(isA<FirebaseException>()),
      );
      expect(store.listings, isEmpty);
      store.dispose();
    });

    test('updateListing rolls back and rethrows when Firestore '
        'rejects the write', () async {
      final store = ListingsStore(
        service: _RejectingListingsService(),
        listingsStream: Stream<List<Listing>>.value([usdListing()]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await expectLater(
        store.updateListing(usdListing(sell: 6000)),
        throwsA(isA<FirebaseException>()),
      );
      expect(store.listings.first.sellPrice, 5348);
      store.dispose();
    });

    test('setListingActive rolls back and rethrows when Firestore '
        'rejects the write', () async {
      final store = ListingsStore(
        service: _RejectingListingsService(),
        listingsStream: Stream<List<Listing>>.value([usdListing()]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await expectLater(
        store.setListingActive('listing-1', false),
        throwsA(isA<FirebaseException>()),
      );
      expect(store.listings.first.active, isTrue);
      store.dispose();
    });
  });

  group('FcmService (no Firebase)', () {
    test('init with the placeholder key completes and stays token-less',
        () async {
      final fcm = FcmService();
      await fcm.init(vapidKey: kFcmVapidKey);
      expect(fcm.token, isNull);
      expect(fcm.permissionGranted, isFalse);
      expect(await fcm.requestPermissionAndStoreToken(), isFalse);
      fcm.dispose();
    });
  });

  group('parseFirestoreDate', () {
    test('handles Timestamp, ISO string, millis and null', () {
      expect(
        parseFirestoreDate(Timestamp.fromDate(createdAt))
            ?.millisecondsSinceEpoch,
        createdAt.millisecondsSinceEpoch,
      );
      expect(parseFirestoreDate(createdAt.toIso8601String()), createdAt);
      expect(
        parseFirestoreDate(createdAt.millisecondsSinceEpoch)
            ?.millisecondsSinceEpoch,
        createdAt.millisecondsSinceEpoch,
      );
      expect(parseFirestoreDate(null), isNull);
      expect(parseFirestoreDate(42.5), isNull);
    });
  });

  // Admin role resolution — proves the 2026-12-06 fix: the admin
  // email must read as 'admin' synchronously (no 'user' flicker
  // on first sign-in) and the stored users/{uid}.role must be
  // synced to 'admin' (the console showed 'user' while the app
  // showed 'Admin'). Driven with fakes — no Firebase.
  group('Admin role resolution (sync + stored role)', () {
    test('admin email resolves to admin immediately, before any '
        'auth event', () async {
      final authChanges = StreamController<User?>();
      final admin = _FakeUser(uid: 'admin-uid', email: kAdminEmail);
      final docRef = _FakeDocRef(data: {'role': 'user'});
      final auth = AuthService(
        auth: _FakeAuth(user: admin, authChanges: authChanges.stream),
        firestore: _FakeFirestore(docRef),
      );
      // No auth event has been delivered yet — the role must
      // already be 'admin' from the synchronously-available
      // currentUser. (Before the fix this was 'user' until the
      // first auth-state event arrived.)
      expect(auth.currentRole, 'admin');
      expect(auth.isAdmin, isTrue);
      expect(await auth.roleStream.first, 'admin');
      auth.dispose();
      await authChanges.close();
    });

    test('the admin doc role is synced to admin on the auth event',
        () async {
      final authChanges = StreamController<User?>();
      final admin = _FakeUser(uid: 'admin-uid', email: kAdminEmail);
      final docRef = _FakeDocRef(data: {'role': 'user'});
      final auth = AuthService(
        auth: _FakeAuth(user: admin, authChanges: authChanges.stream),
        firestore: _FakeFirestore(docRef),
      );
      authChanges.add(admin);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(docRef.updated?['role'], 'admin');
      expect(docRef.updated?['updatedAt'], isA<FieldValue>());
      expect(auth.currentRole, 'admin');
      auth.dispose();
      await authChanges.close();
    });

    test('a non-admin keeps the stored doc role and is never '
        'given the admin sync', () async {
      final authChanges = StreamController<User?>();
      final user = _FakeUser(uid: 'agent-uid', email: 'agent@gmail.com');
      final docRef = _FakeDocRef(
        data: {'role': 'agent'},
        snapshots: Stream<Map<String, dynamic>?>.value({'role': 'agent'}),
      );
      final auth = AuthService(
        auth: _FakeAuth(user: user, authChanges: authChanges.stream),
        firestore: _FakeFirestore(docRef),
      );
      expect(auth.currentRole, 'user'); // doc not loaded yet
      authChanges.add(user);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(auth.currentRole, 'agent');
      expect(auth.isAdmin, isFalse);
      expect(docRef.updated, isNull);
      auth.dispose();
      await authChanges.close();
    });
  });
}

// Fakes for the admin-role tests above. Fake throws
// UnimplementedError for anything not overridden, so every member
// the code under test touches is overridden here.

/// A listings service whose every write is rejected by Firestore
/// (rules deny) — the 2026-12-13 disappearing-listing regression.
class _RejectingListingsService extends ListingsService {
  FirebaseException get _denied => FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Missing or insufficient permissions.',
      );

  @override
  Future<void> addListing(Listing listing) async => throw _denied;

  @override
  Future<void> updateListing(Listing listing) async => throw _denied;

  @override
  Future<void> setListingActive(String id, bool active) async =>
      throw _denied;
}
class _FakeUser extends Fake implements User {
  _FakeUser({required this.uid, required this.email});
  @override
  final String uid;
  @override
  final String? email;
  @override
  bool get emailVerified => true;
  @override
  String? get displayName => 'Gary';
  @override
  String? get photoURL => null;
}

class _FakeAuth extends Fake implements FirebaseAuth {
  _FakeAuth({User? user, Stream<User?>? authChanges})
      : _user = user,
        _authChanges = authChanges ?? Stream<User?>.value(user);
  final User? _user;
  final Stream<User?> _authChanges;
  @override
  User? get currentUser => _user;
  @override
  Stream<User?> authStateChanges() => _authChanges;
}

// ignore: subtype_of_sealed_class
class _FakeDocSnapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDocSnapshot(this._data);
  final Map<String, dynamic>? _data;
  @override
  bool get exists => _data != null;
  @override
  Map<String, dynamic>? data() => _data;
}

// ignore: subtype_of_sealed_class, must_be_immutable
class _FakeDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(
      {Map<String, dynamic>? data,
      Stream<Map<String, dynamic>?>? snapshots})
      : _data = data,
        _snapshots = snapshots;
  Map<String, dynamic>? _data;
  final Stream<Map<String, dynamic>?>? _snapshots;
  Map<String, dynamic>? updated;
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get(
          [GetOptions? options]) async =>
      _FakeDocSnapshot(_data);
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) =>
      (_snapshots ?? Stream<Map<String, dynamic>?>.value(_data))
          .map(_FakeDocSnapshot.new);
  @override
  Future<void> set(Map<String, dynamic> data,
      [SetOptions? options]) async {
    _data = data;
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    updated = Map<String, dynamic>.from(data);
    _data = {...?_data, ...updated!};
  }
}

// ignore: subtype_of_sealed_class
class _FakeCollection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollection(this.docRef);
  final _FakeDocRef docRef;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) => docRef;
}

class _FakeFirestore extends Fake implements FirebaseFirestore {
  _FakeFirestore(this.docRef);
  final _FakeDocRef docRef;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _FakeCollection(docRef);
}

// Fakes for the My Listings query tests. The fake query serves a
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

  /// The fields the service filtered on — proves the query still
  /// carries the filter the rules can prove (agentId / active).
  final List<Object> whereFields = [];

  /// The stream cap the service put on the query
  /// (stream_limits.dart) — snapshots truncate to it.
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
    whereFields.add(field);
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
