// TrustPay listings — raw Firestore operations (see
// backend-schema.md §2.3). No UI state here; [ListingsStore]
// (listings_store.dart) wraps this with the optimistic local list
// the Marketplace watches.
//
// Queries carry the filter the rules can prove, or Firestore
// rejects them:
//  - public Marketplace: where('active', isEqualTo: true)
//  - agent dashboard:   where('agentId', isEqualTo: <own uid>)
// A query with neither filter fails. Neither query uses orderBy:
// an equality filter + orderBy on a different field needs a
// composite index, and no composite index exists for
// (active, createdAt) or (agentId, createdAt) in the monad
// project — the (currency, active, createdAt) index does NOT
// serve either query. Instead both queries are a single
// equality filter (served by the automatic single-field index)
// and newest-first order is applied in memory below.
//
// Error handling: the streams degrade to an empty list on any
// error, via await-for + try/catch. NOTE: try/catch around
// `yield*` does NOT catch stream errors (verified by a probe
// test 2026-12-06: both sync and async stream errors propagate
// out of the generator) — that is why the old code showed
// "Something went wrong" on every Agent Dashboard view when
// the My Listings query failed for a missing index. Do NOT
// "simplify" these methods back to yield* + try/catch.
//
// Every method degrades instead of crashing: when Firestore is
// not usable (Firebase unavailable, offline, tests) the
// streams yield an empty list and the writes throw a StateError
// the caller catches. The store turns those into a local-only
// listing + an [ListingsStore.error] the UI can show.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../data.dart';
import '../name_screening.dart';
import '../rates.dart';
import 'stream_limits.dart';

class ListingsService {
  final FirebaseFirestore? _firestoreOverride;

  ListingsService({FirebaseFirestore? firestore})
      : _firestoreOverride = firestore;

  /// Null when Firebase was never initialised (tests) or
  /// initialisation failed. Never throws.
  FirebaseFirestore? get _db {
    if (_firestoreOverride != null) return _firestoreOverride;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>>? get _collection =>
      _db?.collection('listings');

  List<Listing> _fromSnapshot(QuerySnapshot<Map<String, dynamic>> snap) =>
      snap.docs
          .map((d) {
            try {
              return Listing.fromMap(d.data(), docId: d.id);
            } catch (_) {
              // A malformed listing must not kill the whole list.
              return null;
            }
          })
          .whereType<Listing>()
          .toList();

  /// Public Marketplace: active listings only, newest first.
  /// Single equality filter only — no orderBy (see the file doc
  /// comment: no composite index exists for it). Newest-first
  /// order is applied in memory by [_sortedNewestFirst].
  Stream<List<Listing>> watchPublicListings() async* {
    final collection = _collection;
    if (collection == null) {
      yield const <Listing>[];
      return;
    }
    try {
      await for (final snap
          in collection
              .where('active', isEqualTo: true)
              .limit(kPublicListingsLimit)
              .snapshots()) {
        yield _sortedNewestFirst(_fromSnapshot(snap));
      }
    } catch (_) {
      yield const <Listing>[];
    }
  }

  /// An agent's own listings (active and paused), newest first,
  /// for the Agent Dashboard. Single equality filter only — no
  /// orderBy (see the file doc comment: no composite index
  /// exists for (agentId, createdAt)).
  Stream<List<Listing>> watchMyListings(String uid) async* {
    final collection = _collection;
    if (collection == null) {
      yield const <Listing>[];
      return;
    }
    try {
      await for (final snap
          in collection
              .where('agentId', isEqualTo: uid)
              .limit(kMyListingsLimit)
              .snapshots()) {
        yield _sortedNewestFirst(_fromSnapshot(snap));
      }
    } catch (_) {
      yield const <Listing>[];
    }
  }

  /// Newest first. The queries above carry no orderBy (no
  /// composite index exists for them), so ordering happens here
  /// in memory — an agent's own listings are few and the public
  /// list is small.
  List<Listing> _sortedNewestFirst(List<Listing> listings) {
    final sorted = List<Listing>.of(listings);
    sorted.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return sorted;
  }

  /// Creates a listing. The rules require an approved agent — or
  /// the admin — (users/{uid}.role == 'agent', or the admin email),
  /// agentId == the caller's uid, prices/amounts > 0 and maxAmount
  /// >= minAmount. The doc id is the listing's own id (generated
  /// by the post form).
  Future<void> addListing(Listing listing) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    if (!_validListingFields(listing)) {
      throw ArgumentError('Listing fields are not valid.');
    }
    // toMap already stamps server timestamps; pin them here too
    // so this write can never carry a client clock (audit H1).
    await collection.doc(listing.id).set(listing.toMap()
      ..['createdAt'] = FieldValue.serverTimestamp()
      ..['updatedAt'] = FieldValue.serverTimestamp());
  }

  /// Updates a listing's editable fields. agentId and createdAt
  /// are immutable (the rules reject changing them), so only the
  /// editable fields + updatedAt are written.
  Future<void> updateListing(Listing listing) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    if (!_validListingFields(listing)) {
      throw ArgumentError('Listing fields are not valid.');
    }
    await collection.doc(listing.id).update({
      'agentName': listing.agentName,
      'agentVerified': listing.agentVerified,
      'currency': listing.currency,
      'sellPrice': listing.sellPrice,
      'buyPrice': listing.buyPrice,
      'pricingMode': listing.pricingMode,
      'buyMarginPct': listing.buyMarginPct,
      'sellMarginPct': listing.sellMarginPct,
      'minAmount': listing.minAmount,
      'maxAmount': listing.maxAmount,
      // Bounds must ride along or an edit could never set/clear
      // them (the rules validate the merged doc either way).
      'priceFloor': listing.priceFloor,
      'priceCeiling': listing.priceCeiling,
      'active': listing.active,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Parses a number typed into the listing form. Commas (the
  /// thousands separators [formatForeign] adds when editing) and
  /// surrounding spaces are ignored. Returns null for anything
  /// that is not a finite number: empty/non-numeric text, and
  /// also 'NaN' / 'Infinity', which [double.tryParse] ACCEPTS —
  /// NaN slips past every `<= 0` check (all NaN comparisons are
  /// false) and then fails the rules' `> 0` checks, so the
  /// write was rejected with only a generic snackbar
  /// (2026-12-13 listing-rejection diagnosis).
  static double? parseListingNumber(String text) {
    final value = double.tryParse(text.replaceAll(',', '').trim());
    if (value == null || !value.isFinite) return null;
    return value;
  }

  /// Client-side mirror of the firestore.rules listings write
  /// rules. The rules are the real enforcement; these only give
  /// the UI a fast, readable error. Keep in sync with
  /// firestore.rules and backend-schema.md §2.3. An approved
  /// agent — or the admin — may write ONLY their own listings
  /// (agentId == their uid), with valid prices/amounts. The admin
  /// has NO blanket edit/delete over other agents' listings.
  static bool canCreateListing({
    required Listing listing,
    required String uid,
    required bool isAgent,
    required bool isAdmin,
  }) {
    if (uid.isEmpty || (!isAgent && !isAdmin)) return false;
    if (listing.agentId != uid) return false;
    return _validListingFields(listing, allowReservedName: isAdmin);
  }

  static bool canUpdateListing({
    required Listing existing,
    required Listing updated,
    required String uid,
    required bool isAgent,
    required bool isAdmin,
  }) {
    if (uid.isEmpty || (!isAgent && !isAdmin)) return false;
    if (existing.agentId != uid) return false;
    if (updated.agentId != existing.agentId) return false;
    if (updated.createdAt != existing.createdAt) return false;
    return _validListingFields(updated, allowReservedName: isAdmin);
  }

  static bool canDeleteListing({
    required Listing listing,
    required String uid,
    required bool isAgent,
    required bool isAdmin,
  }) {
    if (uid.isEmpty || (!isAgent && !isAdmin)) return false;
    return listing.agentId == uid;
  }

  /// The rules' field validation: known currency, prices > 0,
  /// minAmount > 0, maxAmount >= minAmount. (The rules' `is
  /// string` / `is number` / `is bool` / `is timestamp` checks are
  /// vacuous in Dart — the model is typed.)
  static bool _validListingFields(Listing listing,
      {bool allowReservedName = false}) {
    // H4: agentName is public identity — no Admin/TrustPay
    // impersonation (the admin's own listing is exempt).
    if (!allowReservedName &&
        isReservedDisplayName(listing.agentName)) {
      return false;
    }
    if (!kRateOrder.contains(listing.currency)) return false;
    // NaN/Infinity are numbers in Dart and Firestore, but NaN
    // fails every rules comparison (`sellPrice > 0` is false)
    // and Infinity is not a sane price — reject both here.
    if (!listing.sellPrice.isFinite || !listing.buyPrice.isFinite) {
      return false;
    }
    if (!listing.minAmount.isFinite || !listing.maxAmount.isFinite) {
      return false;
    }
    if (listing.sellPrice <= 0 || listing.buyPrice <= 0) return false;
    if (listing.pricingMode != 'fixed' &&
        listing.pricingMode != 'floating') {
      return false;
    }
    for (final m in [listing.buyMarginPct, listing.sellMarginPct]) {
      if (!m.isFinite || m < -10 || m > 10) return false;
    }
    for (final b in [listing.priceFloor, listing.priceCeiling]) {
      if (b != null && (!b.isFinite || b <= 0)) return false;
    }
    if (listing.priceFloor != null &&
        listing.priceCeiling != null &&
        listing.priceFloor! >= listing.priceCeiling!) {
      return false;
    }
    if (listing.minAmount <= 0) return false;
    if (listing.maxAmount < listing.minAmount) return false;
    // Rules caps (H3): mirror so the UI fails fast, not rules.
    if (listing.sellPrice > 10000000 || listing.buyPrice > 10000000) {
      return false;
    }
    if (listing.maxAmount > 1000000000) return false;
    if (listing.agentName.isEmpty || listing.agentName.length > 80) {
      return false;
    }
    return true;
  }

  /// Pauses (false) or resumes (true) a listing. Paused listings
  /// leave the public Marketplace but stay in the dashboard.
  Future<void> setListingActive(String id, bool active) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    await collection.doc(id).update({
      'active': active,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
