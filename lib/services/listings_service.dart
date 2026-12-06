// TrustPay listings — raw Firestore operations (see
// backend-schema.md §2.3). No UI state here; [ListingsStore]
// (listings_store.dart) wraps this with the optimistic local list
// the Marketplace watches.
//
// Queries carry the filter the rules can prove, or Firestore
// rejects them:
//  - public Marketplace: where('active', isEqualTo: true)
//  - agent dashboard:   where('agentId', isEqualTo: <own uid>)
// A query with neither filter fails. Both queries also order by
// createdAt desc, which needs a composite index the first time it
// runs — Firestore returns an error containing a console link
// that creates the exact index (backend-schema.md §4.3).
//
// Every method degrades instead of crashing: when Firestore is
// not usable (Firebase unavailable, offline, tests) the
// streams yield an empty list and the writes throw a StateError
// the caller catches. The store turns those into a local-only
// listing + an [ListingsStore.error] the UI can show.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../data.dart';
import '../rates.dart';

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
  Stream<List<Listing>> watchPublicListings() async* {
    final collection = _collection;
    if (collection == null) {
      yield const <Listing>[];
      return;
    }
    try {
      yield* collection
          .where('active', isEqualTo: true)
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map(_fromSnapshot);
    } catch (_) {
      yield const <Listing>[];
    }
  }

  /// An agent's own listings (active and paused), newest first,
  /// for the Agent Dashboard.
  Stream<List<Listing>> watchMyListings(String uid) async* {
    final collection = _collection;
    if (collection == null) {
      yield const <Listing>[];
      return;
    }
    try {
      yield* collection
          .where('agentId', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map(_fromSnapshot);
    } catch (_) {
      yield const <Listing>[];
    }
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
    await collection.doc(listing.id).set(listing.toMap());
  }

  /// Updates a listing's editable fields. agentId and createdAt
  /// are immutable (the rules reject changing them), so only the
  /// editable fields + updatedAt are written.
  Future<void> updateListing(Listing listing) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    await collection.doc(listing.id).update({
      'agentName': listing.agentName,
      'currency': listing.currency,
      'sellPrice': listing.sellPrice,
      'buyPrice': listing.buyPrice,
      'minAmount': listing.minAmount,
      'maxAmount': listing.maxAmount,
      'active': listing.active,
      'updatedAt': FieldValue.serverTimestamp(),
    });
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
    return _validListingFields(listing);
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
    return _validListingFields(updated);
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
  static bool _validListingFields(Listing listing) {
    if (!kRateOrder.contains(listing.currency)) return false;
    if (listing.sellPrice <= 0 || listing.buyPrice <= 0) return false;
    if (listing.minAmount <= 0) return false;
    if (listing.maxAmount < listing.minAmount) return false;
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
