// TrustPay agent applications — Firestore (see
// backend-schema.md §2.2).
//
// One document per applicant, id == applicant's Auth uid.
// Lifecycle: anyone signed in creates their own application
// (status must be 'pending'); the applicant may edit details
// while pending but may NEVER change status; only the admin may
// move status, and only pending -> approved or pending ->
// rejected. Approval is two writes done together (batch):
// application status = 'approved' AND users/{uid}.role = 'agent'.
//
// Role while pending: filing an application also flips the
// applicant's users/{uid}.role to 'agent-pending' — the rules
// allow a user to move THEMSELVES 'user' -> 'agent-pending' and
// nothing else, so the Dashboard pending state is driven by the
// role. Rejection flips the role back to 'user' (in the same
// decideApplication batch), so a rejected applicant sees the
// form again and may re-apply: the rules allow the applicant to
// move a 'rejected' application back to 'pending' with fresh
// details, and the admin may reopen one the same way
// (rejected -> pending, decision cleared).
//
// Graceful degradation: with no usable Firestore the stream
// yields an empty list and the writes throw a StateError the
// caller catches; nothing here crashes the app.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../data.dart';
import '../name_screening.dart';
import 'auth_service.dart';
import 'stream_limits.dart';

class ApplicationsService {
  final FirebaseFirestore? _firestoreOverride;
  final AuthService? _auth;

  ApplicationsService({FirebaseFirestore? firestore, AuthService? authService})
      : _firestoreOverride = firestore,
        _auth = authService;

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
      _db?.collection('agentApplications');

  String? get _uid => _auth?.currentUser?.uid;

  /// Files (or re-files) the signed-in user's application with
  /// status 'pending'. Throws when Firestore is unusable, nobody
  /// is signed in, or the fields are invalid. Filing also flips
  /// the applicant's role to 'agent-pending' (rules allow that
  /// self-move); a rejected application can be re-filed this way
  /// (rules allow rejected -> pending). The role flip is
  /// best-effort — if it fails, the application itself is still
  /// filed and the failure is only logged.
  Future<void> submitApplication({
    required String name,
    required String contact,
    required List<String> currencies,
  }) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    final uid = _uid;
    if (uid == null || uid.isEmpty) {
      throw StateError('Sign in to apply as an agent.');
    }
    if (name.trim().isEmpty) {
      throw ArgumentError('Name is empty.');
    }
    // H4: an applicant name must not impersonate Admin/TrustPay
    // (it becomes the agent's public identity). Rules mirror.
    if (isReservedDisplayName(name)) {
      throw ArgumentError('Name is not allowed.');
    }
    if (contact.trim().isEmpty) {
      throw ArgumentError('Contact is empty.');
    }
    // Rules caps (H3) mirrored for a fast, readable error.
    if (contact.trim().length > 120) {
      throw ArgumentError('Contact is too long.');
    }
    if (currencies.isEmpty) {
      throw ArgumentError('Pick at least one currency.');
    }
    if (currencies.length > 5 ||
        currencies.any((c) =>
            !const ['USD', 'THB', 'KRW', 'MYR', 'SGD'].contains(c))) {
      throw ArgumentError('Unknown currency.');
    }
    await collection.doc(uid).set({
      'applicantId': uid,
      'name': name.trim(),
      'contact': contact.trim(),
      'currencies': currencies,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    // Mark the applicant as pending so the Dashboard shows the
    // "under review" state instead of the form again. The rules
    // allow exactly this self-move ('user' -> 'agent-pending').
    try {
      await _db?.collection('users').doc(uid).update({
        'role': 'agent-pending',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('submitApplication: role flip failed: $e');
    }
  }

  /// The admin's queue: pending applications, newest first.
  /// Empty when Firestore is unusable.
  Stream<List<AgentApplication>> watchPendingApplications() async* {
    final collection = _collection;
    if (collection == null) {
      yield const <AgentApplication>[];
      return;
    }
    try {
      yield* collection
          .where('status', isEqualTo: 'pending')
          .orderBy('createdAt', descending: true)
          .limit(kPendingApplicationsLimit)
          .snapshots()
          .map((snap) => snap.docs
              .map((d) {
                try {
                  return AgentApplication.fromMap(d.data(), docId: d.id);
                } catch (_) {
                  // A malformed application must not kill the queue.
                  return null;
                }
              })
              .whereType<AgentApplication>()
              .toList());
    } catch (_) {
      yield const <AgentApplication>[];
    }
  }

  /// Approves or rejects an application (admin only). Approval
  /// sets the application status AND users/{uid}.role = 'agent'
  /// in one batch so the two can never drift apart. Rejection
  /// sets the status AND flips the role back to 'user', so the
  /// rejected applicant sees the form again and may re-apply
  /// (rules allow the applicant's rejected -> pending move).
  /// [note] is an optional admin note (e.g. rejection reason).
  /// Throws when Firestore is unusable; the rules reject
  /// non-admin callers.
  ///
  /// Reopen (rejected -> pending, decision cleared) is allowed by
  /// the rules for the admin, but no admin-panel button calls it
  /// yet — a future panel addition can do a plain update of
  /// status/decidedAt/decidedBy/note on the application plus a
  /// users/{uid}.role = 'agent-pending' flip.
  Future<void> decideApplication(String uid, bool approved,
      {String? note}) async {
    final db = _db;
    if (db == null) {
      throw StateError('Firestore is not available.');
    }
    final adminUid = _uid ?? '';
    if (adminUid.isEmpty) {
      throw StateError('Sign in as admin to decide applications.');
    }
    if (note != null && note.length > 500) {
      throw ArgumentError('Note is too long.');
    }
    final batch = db.batch();
    final appUpdate = <String, dynamic>{
      'status': approved ? 'approved' : 'rejected',
      'decidedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'decidedBy': adminUid,
    };
    if (note != null) appUpdate['note'] = note;
    batch.update(db.collection('agentApplications').doc(uid), appUpdate);
    if (approved) {
      batch.update(db.collection('users').doc(uid), {
        'role': 'agent',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      // Rejection returns the applicant to plain 'user' so they
      // can re-apply (their next submit flips it to
      // 'agent-pending' again).
      batch.update(db.collection('users').doc(uid), {
        'role': 'user',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
}
