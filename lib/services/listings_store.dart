// TrustPay listings store — the Marketplace's source of truth.
//
// Firestore-backed (see backend-schema.md §2.3, [ListingsService]).
// [listings] is the public ACTIVE listings, newest first. This
// REPLACES the old per-browser localStorage store: listings are
// shared now, and nothing migrates (the old store was per-browser,
// so there is nothing shared to carry over).
//
// Graceful degradation (Firebase unavailable / offline /
// tests): writes are optimistic — the listing appears locally
// immediately and the Firestore write is best-effort. A failed
// write never throws out of [addListing]/[updateListing]/
// [setListingActive] (the post form calls addListing without
// awaiting it, so a thrown error would surface as an unhandled
// async error); instead the failure is logged and the listing
// stays visible locally. When Firestore becomes reachable the
// remote snapshot replaces the local list.
//
// [listingsStream] is a test seam: pass a fake stream of listings
// and the store runs entirely off it (see
// test/backend_services_test.dart). [authService] supplies the uid
// for new listings.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data.dart';
import 'auth_service.dart';
import 'listings_service.dart';

class ListingsStore extends ChangeNotifier {
  final ListingsService _service;
  final AuthService? _auth;

  final List<Listing> _listings = [];
  StreamSubscription<List<Listing>>? _sub;

  ListingsStore({
    AuthService? authService,
    ListingsService? service,
    Stream<List<Listing>>? listingsStream,
  })  : _auth = authService,
        _service = service ?? ListingsService() {
    _subscribe(listingsStream);
  }

  /// Public ACTIVE listings, newest first.
  List<Listing> get listings => List.unmodifiable(_listings);

  void _subscribe(Stream<List<Listing>>? injected) {
    try {
      final stream = injected ?? _service.watchPublicListings();
      _sub = stream.listen(
        (remote) {
          _mergeRemote(remote);
          notifyListeners();
        },
        onError: (Object e) {
          debugPrint('TrustPay ListingsStore: listings stream failed: $e');
        },
      );
    } catch (e) {
      debugPrint('TrustPay ListingsStore: could not subscribe: $e');
    }
  }

  /// The remote snapshot is authoritative for the listings it
  /// knows about; optimistic local entries not yet in the remote
  /// set (just posted while offline) are kept alongside it.
  void _mergeRemote(List<Listing> remote) {
    final remoteIds = remote.map((l) => l.id).toSet();
    final pending =
        _listings.where((l) => !remoteIds.contains(l.id)).toList();
    _listings
      ..clear()
      ..addAll(remote)
      ..addAll(pending);
    _sort();
  }

  void _sort() {
    _listings.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  String get _uid => _auth?.currentUser?.uid ?? '';

  /// Posts a listing. The agent id comes from the signed-in user
  /// unless the listing already carries one (the dashboard form
  /// sets it). Inserts locally first, then writes to Firestore;
  /// a failed write is logged and the local entry stays (see the
  /// file doc comment).
  Future<void> addListing(Listing listing) async {
    final uid = _uid;
    final withAgent = uid.isEmpty || listing.agentId.isNotEmpty
        ? listing
        : listing.copyWith(agentId: uid);
    _listings.removeWhere((l) => l.id == withAgent.id);
    _listings.insert(0, withAgent);
    _sort();
    notifyListeners();
    try {
      await _service.addListing(withAgent);
    } catch (e) {
      debugPrint('TrustPay ListingsStore: addListing failed: $e');
    }
  }

  /// Edits a listing. Applies locally first, then writes the
  /// editable fields to Firestore (best-effort, see [addListing]).
  Future<void> updateListing(Listing listing) async {
    final index = _listings.indexWhere((l) => l.id == listing.id);
    if (index >= 0) {
      _listings[index] = listing;
      _sort();
      notifyListeners();
    }
    try {
      await _service.updateListing(listing);
    } catch (e) {
      debugPrint('TrustPay ListingsStore: updateListing failed: $e');
    }
  }

  /// Pauses (false) or resumes (true) a listing. Applies locally
  /// first, then writes to Firestore (best-effort, see
  /// [addListing]).
  Future<void> setListingActive(String id, bool active) async {
    final index = _listings.indexWhere((l) => l.id == id);
    if (index >= 0) {
      _listings[index] = _listings[index].copyWith(active: active);
      notifyListeners();
    }
    try {
      await _service.setListingActive(id, active);
    } catch (e) {
      debugPrint('TrustPay ListingsStore: setListingActive failed: $e');
    }
  }

  /// An agent's own listings (active and paused), newest first,
  /// for the Agent Dashboard. Empty when Firestore is unusable.
  Stream<List<Listing>> watchMyListings(String uid) =>
      _service.watchMyListings(uid);

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
