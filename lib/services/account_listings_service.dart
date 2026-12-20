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
import '../name_screening.dart';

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

  /// Report a listing for admin review (audit M3): writes
  /// reports/{id} {reporterId, listingId, reason, createdAt}.
  /// Throws on failure so the UI never fakes a sent report.
  Future<void> reportListing({
    required String listingId,
    required String reporterId,
    required String reason,
  });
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
    if (!isValidListing(listing)) {
      throw ArgumentError('Listing fields are not valid.');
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
      // Leaving 'reserved' (or never entering it via this path)
      // clears the reserver so a stale reservedBy can never
      // authorise anything against a re-listed account.
      if (status != 'reserved') ...{
        'reservedBy': FieldValue.delete(),
        'reservedAt': FieldValue.delete(),
      },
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
      // The order must match the listing as it stands NOW
      // (audit C2, client side): a stale card / edited price
      // must not open escrow at the old terms. Rules re-check
      // the same fields server-side.
      final priceMmk = (data['priceMmk'] as num?)?.round();
      if (data['sellerId'] != order.agentId ||
          priceMmk == null ||
          priceMmk != order.exchangeMmk ||
          (data['title'] as String? ?? '') != order.title) {
        throw StateError('This account listing has changed. '
            'Please reopen it and try again.');
      }
      final orderData = order
          .copyWith(id: orderRef.id, status: 'pending_agent')
          .toMap()
        ..['createdAt'] = FieldValue.serverTimestamp()
        ..['updatedAt'] = FieldValue.serverTimestamp();
      tx.set(orderRef, orderData);
      tx.update(listingRef, {
        'status': 'reserved',
        // Who reserved it and when (server time, audit C3/H1):
        // rules can now require reservedBy == the sibling
        // order's buyerId, so a bare status flip with no order
        // (reserve-griefing) is distinguishable and rejectable.
        'reservedBy': order.buyerId,
        'reservedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    return orderRef.id;
  }

  @override
  Future<void> reportListing({
    required String listingId,
    required String reporterId,
    required String reason,
  }) async {
    final db = _db;
    if (db == null) {
      throw StateError('Firestore is not available.');
    }
    if (listingId.isEmpty || reporterId.isEmpty) {
      throw ArgumentError('Missing listing or reporter.');
    }
    final trimmed = reason.trim();
    if (trimmed.length > 500) {
      throw ArgumentError('Report reason is too long.');
    }
    // Exactly these four fields (rules: hasOnly + reporterId ==
    // caller + createdAt == request.time; read admin-only).
    await db.collection('reports').add({
      'reporterId': reporterId,
      'listingId': listingId,
      'reason': trimmed,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// imageUrl sanity (audit M3): empty is fine (placeholder);
  /// otherwise https only, a real public host, no credentials,
  /// no localhost/private-IP host, length capped. Viewers'
  /// devices load this URL automatically, so anything that
  /// looks like a tracking/internal endpoint is rejected here
  /// and never rendered (see the card thumbnail).
  static bool isValidImageUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return true;
    if (trimmed.length > 500) return false;
    if (trimmed.contains(RegExp(r'\s'))) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'https') return false;
    if (uri.userInfo.isNotEmpty) return false;
    if (uri.hasPort && uri.port != 443) return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty || host == 'localhost' ||
        host.endsWith('.local') || host.endsWith('.internal')) {
      return false;
    }
    // IPv4 literal: reject private / loopback / link-local.
    final ip = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$')
        .firstMatch(host);
    if (ip != null) {
      final octets = [for (var i = 1; i <= 4; i++) int.parse(ip[i]!)];
      if (octets.any((o) => o > 255)) return false;
      final a = octets[0], b = octets[1];
      if (a == 10 || a == 127 || a == 0 ||
          (a == 172 && b >= 16 && b <= 31) ||
          (a == 192 && b == 168) ||
          (a == 169 && b == 254)) {
        return false;
      }
      return true;
    }
    if (host.contains(':')) return false; // no IPv6 literals
    // Hostname: dotted labels, alpha TLD of 2+ chars.
    return RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?'
            r'(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,}$')
        .hasMatch(host);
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
    if (listing.priceMmk <= 0 || listing.priceMmk > 1000000000000) {
      return false;
    }
    if (listing.sellerName.trim().isEmpty ||
        listing.sellerName.length > 80) {
      return false;
    }
    if (!isValidImageUrl(listing.imageUrl)) return false;
    // H4: sellerName is public identity — no impersonation.
    if (isReservedDisplayName(listing.sellerName)) return false;
    return true;
  }
}
