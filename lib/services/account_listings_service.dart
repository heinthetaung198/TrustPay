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
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../data.dart';
import '../name_screening.dart';
import 'stream_limits.dart';
import 'ttl.dart';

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

  /// Buy: reserves the listing AND creates the escrow order
  /// via the reserveAccountOrder HTTPS function (re-audit C3:
  /// no client-side reserve write — a bare reserve / order
  /// without reserve must be impossible, so the server does
  /// both atomically). Returns the created order (fetched
  /// back when possible, else the local order with its new
  /// id) for the escrow landing. Throws
  /// [AccountReserveException] with a localizable code.
  Future<Order> reserveAndCreateOrder(Order order);

  /// Report a listing for admin review (audit M3): writes
  /// reports/{id} {reporterId, listingId, reason, createdAt,
  /// expiresAt}. Throws on failure so the UI never fakes a
  /// sent report.
  Future<void> reportListing({
    required String listingId,
    required String reporterId,
    required String reason,
  });
}

/// A failed account reserve, with a stable [code] the UI maps
/// to a localized message: 'unavailable' (sold/reserved/gone),
/// 'own_listing', 'unauthenticated', 'network', 'timeout',
/// 'server'. [message] is the server's error text when given
/// (diagnostics only — never shown raw to the buyer).
class AccountReserveException implements Exception {
  final String code;
  final String message;
  const AccountReserveException(this.code, [this.message = '']);
  @override
  String toString() => 'AccountReserveException($code): $message';
}

class FirestoreAccountListingsService implements AccountListingsService {
  final FirebaseFirestore? _firestoreOverride;
  final http.Client? _httpClientOverride;
  final Future<String?> Function()? _idTokenProviderOverride;
  final Uri _reserveEndpoint;
  final Duration _reserveTimeout;
  final String Function()? _requestIdGeneratorOverride;

  /// requestId per listing for an in-flight/uncertain attempt:
  /// reused on retry after timeout/network/5xx so the server
  /// can deduplicate (the first attempt may have succeeded),
  /// cleared on success or a definitive server answer.
  final Map<String, String> _pendingRequestIds = {};

  FirestoreAccountListingsService({
    FirebaseFirestore? firestore,
    http.Client? httpClient,
    Future<String?> Function()? idTokenProvider,
    Uri? reserveEndpoint,
    Duration reserveTimeout = const Duration(seconds: 20),
    String Function()? requestIdGenerator,
  })  : _firestoreOverride = firestore,
        _httpClientOverride = httpClient,
        _idTokenProviderOverride = idTokenProvider,
        _reserveEndpoint = reserveEndpoint ?? defaultReserveEndpoint,
        _reserveTimeout = reserveTimeout,
        _requestIdGeneratorOverride = requestIdGenerator;

  /// reserveAccountOrder HTTPS function (asia-southeast1,
  /// project monaddailynews). Contract: POST JSON
  /// {listingId, requestId} + Authorization: Bearer <Firebase
  /// ID token>; 200 {orderId}; error JSON {error}.
  static final Uri defaultReserveEndpoint = Uri.parse(
      'https://asia-southeast1-monaddailynews.cloudfunctions.net/'
      'reserveAccountOrder');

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
        // Cap BEFORE the in-memory category filter (see
        // stream_limits.dart): bounds reads; past the cap the
        // subset is arbitrary, not newest.
        .limit(kAccountListingsLimit)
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
        .limit(kMyAccountListingsLimit)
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
        'reservedOrderId': FieldValue.delete(),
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

  String _newRequestId() {
    final gen = _requestIdGeneratorOverride;
    if (gen != null) return gen();
    // 128 bits from the secure RNG, hex — unguessable, so a
    // requestId can never be replayed/forged by another buyer.
    final rng = Random.secure();
    return List.generate(
        16, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')
    ).join();
  }

  Future<String?> _idToken() async {
    final provider = _idTokenProviderOverride;
    if (provider != null) return provider();
    try {
      return await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      return null;
    }
  }

  /// Classifies a server error body/status into a stable code.
  static String _reserveErrorCode(int status, String serverError) {
    final e = serverError.toLowerCase();
    if (status == 401 || status == 403 ||
        e.contains('unauthenticated') || e.contains('sign in') ||
        e.contains('id token') || e.contains('auth')) {
      return 'unauthenticated';
    }
    if (e.contains('own listing') || e.contains('your own')) {
      return 'own_listing';
    }
    if (status == 404 || status == 409 ||
        e.contains('no longer available') ||
        e.contains('not available') || e.contains('reserved') ||
        e.contains('sold') || e.contains('not active') ||
        e.contains('not found')) {
      return 'unavailable';
    }
    return 'server';
  }

  static String _serverErrorText(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is String) return error;
        if (error is Map) {
          return '${error['code'] ?? ''} ${error['message'] ?? ''}'.trim();
        }
        final message = decoded['message'];
        if (message is String) return message;
      }
    } catch (_) {
      // Non-JSON error body: status alone classifies it.
    }
    return '';
  }

  @override
  Future<Order> reserveAndCreateOrder(Order order) async {
    final listingId = order.listingId;
    if (listingId.isEmpty) {
      throw const AccountReserveException(
          'unavailable', 'Missing listing id.');
    }
    if (order.buyerId.isEmpty) {
      throw const AccountReserveException(
          'unauthenticated', 'Sign in to place an order.');
    }
    final token = await _idToken();
    if (token == null || token.isEmpty) {
      throw const AccountReserveException(
          'unauthenticated', 'No ID token.');
    }
    // Idempotent per attempt: a retry after an uncertain
    // outcome reuses the same requestId (see field doc).
    final requestId =
        _pendingRequestIds.putIfAbsent(listingId, _newRequestId);
    final client = _httpClientOverride ?? http.Client();
    final http.Response response;
    try {
      response = await client
          .post(
            _reserveEndpoint,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'listingId': listingId,
              'requestId': requestId,
              // Price pin (re-audit2 TOCTOU): the price the
              // buyer saw on the card / confirm sheet. The
              // function 409s if the seller changed it since,
              // instead of locking the buyer into unseen
              // terms. Account order amount == priceMmk.
              'expectedPriceMmk': order.amount.round(),
            }),
          )
          .timeout(_reserveTimeout);
    } on TimeoutException {
      // Uncertain: the server may have created the order.
      // Keep the requestId so a retry deduplicates instead of
      // double-reserving; tell the buyer not to pay yet.
      throw const AccountReserveException('timeout');
    } catch (e) {
      // Network failure — same uncertain-outcome handling.
      throw AccountReserveException('network', '$e');
    } finally {
      if (_httpClientOverride == null) client.close();
    }
    if (response.statusCode != 200) {
      final serverError = _serverErrorText(response.body);
      final code = _reserveErrorCode(response.statusCode, serverError);
      // A definitive answer (4xx) ends the attempt; a 5xx may
      // still have committed, so keep the requestId for retry.
      if (response.statusCode < 500) {
        _pendingRequestIds.remove(listingId);
      }
      throw AccountReserveException(code, serverError);
    }
    _pendingRequestIds.remove(listingId);
    String? orderId;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['orderId'] is String) {
        orderId = decoded['orderId'] as String;
      }
    } catch (_) {
      orderId = null;
    }
    if (orderId == null || orderId.isEmpty) {
      throw const AccountReserveException(
          'server', 'Reserve response had no orderId.');
    }
    // Fetch the server-created order for the escrow landing
    // (authoritative price/title/status/createdAt). The buy
    // already succeeded, so a fetch failure must not fail it:
    // fall back to the local order carrying the new id — the
    // escrow screen's live watch reconciles from there.
    try {
      final snap = await _db?.collection('orders').doc(orderId).get();
      final data = snap?.data();
      if (data != null) return Order.fromMap(data, docId: orderId);
    } catch (e) {
      debugPrint('TrustPay: reserved order fetch failed: $e');
    }
    return order.copyWith(id: orderId, status: 'pending_agent');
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
    // Exactly these six fields (rules: hasOnly + reporterId
    // == caller + createdAt == request.time + expiresAt
    // ~30d TTL bound + status starts open; read admin-only).
    await db.collection('reports').add({
      'reporterId': reporterId,
      'listingId': listingId,
      'reason': trimmed,
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': ttlExpiresAt(),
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
    // Re-audit2: title/platform/description must not
    // impersonate Admin/TrustPay or redirect payment
    // ("Admin Gary — KPay လွှဲ" as a listing title).
    if (isImpersonatingListingTitle(listing.title)) return false;
    if (isImpersonatingListingTitle(listing.platform)) {
      return false;
    }
    if (isImpersonatingListingDescription(listing.description)) {
      return false;
    }
    return true;
  }
}
