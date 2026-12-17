// TrustPay account marketplace — Firestore operations for
// accountListings (game / monetized accounts, Gary 2026-12-17:
// hybrid buyer/seller direct + verified sellers, listings
// publish directly with no admin approval, admin can delete,
// escrow fee 1% same as money).
//
// Queries carry the filter the rules can prove, single equality
// filter only (no composite index), newest-first in memory —
// same pattern as ListingsService:
//  - public market: where('status', isEqualTo: 'active')
//    (category filtered in memory)
//  - my listings:   where('sellerId', isEqualTo: <own uid>)
// Stream errors PROPAGATE (no yield* try/catch — that hid
// errors before); only the null-Firestore degraded case yields
// an empty list. Writes throw; the UI shows the failure.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;

import '../data.dart';

/// Interface so widget tests can inject a fake (same pattern as
/// TelegramService). Production: [FirestoreAccountListingsService].
abstract class AccountListingsService {
  /// Active listings in [category] ('game' | 'monetized'),
  /// newest first.
  Stream<List<AccountListing>> watchActive(String category);

  /// The seller's own listings, every status, newest first.
  Stream<List<AccountListing>> watchMine(String uid);

  /// Publishes a listing directly (no approval step). The doc id
  /// is generated here when [AccountListing.id] is empty; returns
  /// the id used.
  Future<String> createListing(AccountListing listing);

  /// Status move: seller marks own sold, admin moves any, buyer
  /// reserve happens inside [reserveAndCreateOrder].
  Future<void> setStatus(String listingId, String status);

  /// Deletes a listing (own, or any for the admin — rules
  /// enforce; a denial throws and the UI surfaces it).
  Future<void> deleteListing(String listingId);

  /// Buy: creates the escrow order AND reserves the listing in
  /// one transaction, so two buyers cannot both open escrow on
  /// the same account. Throws when the listing is no longer
  /// active. Returns the new order id.
  Future<String> reserveAndCreateOrder(Order order);
}

class FirestoreAccountListingsService implements AccountListingsService {
  final FirebaseFirestore? _firestoreOverride;

  FirestoreAccountListingsService({FirebaseFirestore? firestore})
      : _firestoreOverride = firestore;

  FirebaseFirestore? get _db {
    if (_firestoreOverride != null) return _firestoreOverride;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>>? get _collection =>
      _db?.collection('accountListings');

  List<AccountListing> _fromSnapshot(
          QuerySnapshot<Map<String, dynamic>> snap) =>
      snap.docs
          .map((d) {
            try {
              return AccountListing.fromMap(d.data(), docId: d.id);
            } catch (_) {
              return null; // a malformed listing must not kill the list
            }
          })
          .whereType<AccountListing>()
          .toList();

  List<AccountListing> _sorted(List<AccountListing> listings) {
    final sorted = List<AccountListing>.of(listings);
    sorted.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return sorted;
  }

  @override
  Stream<List<AccountListing>> watchActive(String category) {
    final collection = _collection;
    if (collection == null) {
      return Stream.value(const <AccountListing>[]);
    }
    return collection
        .where('status', isEqualTo: 'active')
        .snapshots()
        .map((snap) => _sorted(_fromSnapshot(snap)
            .where((l) => l.category == category)
            .toList()));
  }

  @override
  Stream<List<AccountListing>> watchMine(String uid) {
    final collection = _collection;
    if (collection == null) {
      return Stream.value(const <AccountListing>[]);
    }
    return collection
        .where('sellerId', isEqualTo: uid)
        .snapshots()
        .map((snap) => _sorted(_fromSnapshot(snap)));
  }

  @override
  Future<String> createListing(AccountListing listing) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    final doc =
        listing.id.isEmpty ? collection.doc() : collection.doc(listing.id);
    final data = listing.toMap()
      ..['status'] = 'active'
      ..['createdAt'] = FieldValue.serverTimestamp()
      ..['updatedAt'] = FieldValue.serverTimestamp();
    await doc.set(data);
    return doc.id;
  }

  @override
  Future<void> setStatus(String listingId, String status) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    await collection.doc(listingId).update({
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> deleteListing(String listingId) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    await collection.doc(listingId).delete();
  }

  @override
  Future<String> reserveAndCreateOrder(Order order) async {
    final db = _db;
    if (db == null) {
      throw StateError('Firestore is not available.');
    }
    if (order.buyerId.isEmpty) {
      throw StateError('Sign in to place an order.');
    }
    final listingRef = db.collection('accountListings').doc(order.listingId);
    final orderRef = db.collection('orders').doc();
    await db.runTransaction((tx) async {
      final snap = await tx.get(listingRef);
      final data = snap.data();
      if (!snap.exists || data == null || data['status'] != 'active') {
        throw StateError('This account is no longer available.');
      }
      if (data['sellerId'] == order.buyerId) {
        throw StateError('You cannot order your own listing.');
      }
      final orderData = order
          .copyWith(id: orderRef.id, status: 'pending_payment')
          .toMap()
        ..['createdAt'] = FieldValue.serverTimestamp()
        ..['updatedAt'] = FieldValue.serverTimestamp();
      tx.set(orderRef, orderData);
      tx.update(listingRef, {
        'status': 'reserved',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    return orderRef.id;
  }

  /// Client-side mirror of the firestore.rules accountListings
  /// create validation (rules are the real enforcement).
  static bool isValidListing(AccountListing listing) {
    if (listing.sellerId.isEmpty) return false;
    if (listing.category != 'game' && listing.category != 'monetized') {
      return false;
    }
    if (listing.platform.trim().isEmpty || listing.platform.length > 60) {
      return false;
    }
    if (listing.title.trim().isEmpty || listing.title.length > 120) {
      return false;
    }
    if (listing.description.trim().isEmpty ||
        listing.description.length > 2000) {
      return false;
    }
    if (listing.priceMmk <= 0) return false;
    if (listing.imageUrl.length > 500) return false;
    if (listing.imageUrl.isNotEmpty &&
        !listing.imageUrl.startsWith('https://')) {
      return false;
    }
    return true;
  }
}
