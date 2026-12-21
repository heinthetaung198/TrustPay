// TrustPay listings store — the Marketplace's source of truth.
//
// Firestore-backed (see backend-schema.md §2.3, [ListingsService]).
// [listings] is the public ACTIVE listings, newest first. This
// REPLACES the old per-browser localStorage store: listings are
// shared now, and nothing migrates (the old store was per-browser,
// so there is nothing shared to carry over).
//
// Graceful degradation (Firebase unavailable / tests): writes
// are optimistic — the listing appears locally immediately. But
// a write Firestore REJECTS (FirebaseException, e.g. the rules
// deny the create) rolls the optimistic entry back and
// RETHROWS, so the dashboard shows its error snackbar instead
// of the listing silently vanishing on the next reload (the
// 2026-12-13 "agent posts, listing disappears" report: the old
// code swallowed every write failure with only a debugPrint,
// the dashboard's My Listings stream never contained the
// listing, and the Marketplace phantom entry died on reload).
// Only the degraded no-Firestore-at-all case (StateError from
// the service, tests / failed init) keeps the local entry and
// never throws — there is no backend to reject anything there.
//
// [listingsStream] is a test seam: pass a fake stream of listings
// and the store runs entirely off it (see
// test/backend_services_test.dart). [authService] supplies the uid
// for new listings.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart'
    show FirebaseException;
import 'package:flutter/foundation.dart';

import '../data.dart';
import '../name_screening.dart';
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
  /// sets it). Inserts locally first, then writes to Firestore.
  /// If Firestore rejects the write (rules deny), the optimistic
  /// entry is removed and the error rethrown so the caller shows
  /// it — never a phantom listing that vanishes on reload. The
  /// no-Firestore degraded case keeps the local entry (see the
  /// file doc comment).
  Future<void> addListing(Listing listing) async {
    final uid = _uid;
    var withAgent = uid.isEmpty || listing.agentId.isNotEmpty
        ? listing
        : listing.copyWith(agentId: uid);
    // agentName is bound to the agent's OWN name by the rules
    // (displayName ?? 'Agent' (never email)) — override whatever the
    // form carried (legacy post-listing typed name included)
    // whenever we know who is signed in.
    final user = _auth?.currentUser;
    if (user != null) {
      withAgent = withAgent.copyWith(
          agentName: ownDisplayName(
              displayName: _auth?.currentDisplayName,
              fallback: 'Agent'),
          agentVerified: _auth?.currentVerified ?? false);
    }
    _listings.removeWhere((l) => l.id == withAgent.id);
    _listings.insert(0, withAgent);
    _sort();
    notifyListeners();
    try {
      await _service.addListing(withAgent);
    } on FirebaseException catch (e) {
      debugPrint('TrustPay ListingsStore: addListing rejected: $e');
      _listings.removeWhere((l) => l.id == withAgent.id);
      notifyListeners();
      rethrow;
    } catch (e) {
      debugPrint('TrustPay ListingsStore: addListing failed: $e');
    }
  }

  /// Edits a listing. Applies locally first, then writes the
  /// editable fields to Firestore. A rejected write rolls the
  /// local entry back and rethrows (see [addListing]).
  Future<void> updateListing(Listing listing) async {
    // Same own-name binding as addListing: editing a legacy
    // listing rewrites agentName to the agent's own name.
    final user = _auth?.currentUser;
    if (user != null) {
      listing = listing.copyWith(
          agentName: ownDisplayName(
              displayName: _auth?.currentDisplayName,
              fallback: 'Agent'),
          agentVerified: _auth?.currentVerified ?? false);
    }
    final index = _listings.indexWhere((l) => l.id == listing.id);
    final previous = index >= 0 ? _listings[index] : null;
    if (index >= 0) {
      _listings[index] = listing;
      _sort();
      notifyListeners();
    }
    try {
      await _service.updateListing(listing);
    } on FirebaseException catch (e) {
      debugPrint('TrustPay ListingsStore: updateListing rejected: $e');
      if (previous != null) {
        final i = _listings.indexWhere((l) => l.id == listing.id);
        if (i >= 0) _listings[i] = previous;
        _sort();
        notifyListeners();
      }
      rethrow;
    } catch (e) {
      debugPrint('TrustPay ListingsStore: updateListing failed: $e');
    }
  }

  /// Pauses (false) or resumes (true) a listing. Applies locally
  /// first, then writes to Firestore. A rejected write rolls
  /// back and rethrows (see [addListing]).
  Future<void> setListingActive(String id, bool active) async {
    final index = _listings.indexWhere((l) => l.id == id);
    final previous = index >= 0 ? _listings[index] : null;
    if (index >= 0) {
      _listings[index] = _listings[index].copyWith(active: active);
      notifyListeners();
    }
    try {
      await _service.setListingActive(id, active);
    } on FirebaseException catch (e) {
      debugPrint(
          'TrustPay ListingsStore: setListingActive rejected: $e');
      if (previous != null) {
        final i = _listings.indexWhere((l) => l.id == id);
        if (i >= 0) _listings[i] = previous;
        notifyListeners();
      }
      rethrow;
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
