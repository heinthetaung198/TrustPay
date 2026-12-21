// Editable display name (Gary 2026-12-22): agents were stuck
// with the email-derived Google name. The name lives on
// users/{uid}.displayName (AuthService.currentDisplayName reads
// it, falling back to the Google name until the doc loads /
// when no name was ever stored).
//
// Listings carry a name SNAPSHOT (listings.agentName,
// accountListings.sellerName) because users docs are
// owner/admin-readable only — other users cannot live-lookup
// the name without exposing email/phone. Saving therefore
// batch-syncs the user's own listings in the SAME atomic
// batch as the users doc, so the Marketplace shows the new
// name immediately. The rules' narrow name-sync clauses check
// the listing name against the POST-batch users doc
// (getAfter), which is what makes one atomic batch legal.
// A pending agent application is renamed in the same batch
// too (approved/rejected applications are history — the
// applicant update clause only allows pending, and including
// one would fail the whole batch).
//
// Caps: 100 money + 100 account listings per save (Firestore
// batch limit is 500 writes; 1 users + 100 + 100 + 1
// application = 202 max). A user with more keeps the users
// name correct and stale snapshots heal on their next listing
// edit (ListingsStore / account form re-stamp the own name).
// Historical orders/chats are NOT touched — their agentName /
// senderName snapshots stay as traded; future orders snapshot
// the synced listing name and future chat messages stamp
// AuthService.currentDisplayName.

import 'package:cloud_firestore/cloud_firestore.dart';

import '../name_screening.dart';

abstract class DisplayNameService {
  /// Validates + normalizes [name], then atomically writes
  /// users/{uid}.displayName and syncs own listing/application
  /// name snapshots. Throws [ArgumentError] on an invalid name
  /// and rethrows Firestore failures so the UI can show them.
  Future<void> updateDisplayName({required String uid, required String name});
}

class FirestoreDisplayNameService implements DisplayNameService {
  final FirebaseFirestore? _firestoreOverride;
  FirestoreDisplayNameService({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  FirebaseFirestore? get _db {
    if (_firestoreOverride != null) return _firestoreOverride;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> updateDisplayName({
    required String uid,
    required String name,
  }) async {
    // Defence in depth: the dialog validates too, but no caller
    // may write an unscreened / out-of-bounds name.
    final error = validateEditedDisplayName(name);
    if (error != null) {
      throw ArgumentError.value(name, 'name', 'Invalid display name: $error');
    }
    final clean = normalizeEditedDisplayName(name);
    final db = _db;
    if (db == null) throw StateError('Firestore is not available.');
    final listings = await db
        .collection('listings')
        .where('agentId', isEqualTo: uid)
        .limit(100)
        .get();
    final accounts = await db
        .collection('accountListings')
        .where('sellerId', isEqualTo: uid)
        .limit(100)
        .get();
    // Own application doc is owner-readable; only a PENDING one
    // may be renamed by the applicant (rules), so only that one
    // joins the batch.
    final application = await db.collection('agentApplications').doc(uid).get();
    final batch = db.batch();
    batch.update(db.collection('users').doc(uid), {
      'displayName': clean,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    for (final d in listings.docs) {
      batch.update(d.reference, {
        'agentName': clean,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    for (final d in accounts.docs) {
      batch.update(d.reference, {
        'sellerName': clean,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    if (application.exists && application.data()?['status'] == 'pending') {
      batch.update(application.reference, {
        'name': clean,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
}
