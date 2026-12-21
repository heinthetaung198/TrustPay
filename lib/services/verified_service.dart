// Admin-granted green verified mark (Gary 2026-12-21).
//
// Source of truth: users/{uid}.verified (admin-only write in
// rules). Listings carry a snapshot (listings.agentVerified /
// accountListings.sellerVerified) because users docs are
// owner/admin-readable only — other users cannot live-lookup
// the flag without exposing email/phone. Granting/removing
// therefore batch-syncs the agent's existing listings in the
// same atomic batch as the users flag, so the mark appears /
// disappears everywhere at once. Caps: 100 money + 100 account
// listings per toggle (batch limit headroom); an agent with
// more keeps the users flag correct and stale snapshots heal
// on their next listing edit (store re-stamps from the flag).

import 'package:cloud_firestore/cloud_firestore.dart';

abstract class VerifiedService {
  Future<void> setVerified(String uid, bool verified);
}

class FirestoreVerifiedService implements VerifiedService {
  final FirebaseFirestore? _firestoreOverride;
  FirestoreVerifiedService({FirebaseFirestore? firestore})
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
  Future<void> setVerified(String uid, bool verified) async {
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
    final batch = db.batch();
    batch.update(db.collection('users').doc(uid), {
      'verified': verified,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    for (final d in listings.docs) {
      batch.update(d.reference, {
        'agentVerified': verified,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    for (final d in accounts.docs) {
      batch.update(d.reference, {
        'sellerVerified': verified,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
}
