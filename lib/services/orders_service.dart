// TrustPay orders — Firestore writes/reads (see
// backend-schema.md §2.4).
//
// One document per confirmed order, created when the user confirms
// the order card on the Marketplace. The money snapshot is fixed
// at order time (price, amount, payMmk, exchangeMmk, feeMmk,
// totalMmk) so the reference rate can never move the totals. Fee
// model UNCHANGED: 1% of the exchange value.
//
// Status lifecycle (the rules enforce it; [canTransition] mirrors
// it client-side so the UI gets a fast, clear error instead of a
// rules rejection):
//   pending_payment -> paid        (buyer)
//   pending_payment -> cancelled  (buyer or admin)
//   paid -> confirmed             (admin)
//   confirmed -> agent_sent       (agent)
//   agent_sent -> completed       (buyer)
//   any open -> disputed          (buyer, agent or admin)
//   disputed -> completed/cancelled/refunded (admin)
//   paid/confirmed -> cancelled   (admin)
// completed / cancelled / refunded are terminal.
//
// Updates are status-only — the rules reject any other field
// change, and orders are never deleted (cancel instead).
//
// Graceful degradation: with Firebase unavailable the
// streams yield empty lists and the writes throw a StateError the
// caller catches; nothing here crashes the app.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;

import '../data.dart';
import 'auth_service.dart';

class OrdersService {
  final FirebaseFirestore? _firestoreOverride;
  final AuthService? _auth;

  OrdersService({FirebaseFirestore? firestore, AuthService? authService})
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
      _db?.collection('orders');

  /// Creates orders/{id} with status 'pending_payment' and
  /// returns the new id. The buyer is the signed-in user (from
  /// [order.buyerId] when set, else the current auth uid). Throws
  /// when Firestore is unusable or nobody is signed in.
  Future<String> createOrder(Order order) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    final buyerId = order.buyerId.isNotEmpty
        ? order.buyerId
        : (_auth?.currentUser?.uid ?? '');
    if (buyerId.isEmpty) {
      throw StateError('Sign in to place an order.');
    }
    final doc = collection.doc();
    final data = order
        .copyWith(
          id: doc.id,
          buyerId: buyerId,
          agentId: order.resolvedAgentId,
          status: 'pending_payment',
        )
        .toMap()
      ..['createdAt'] = FieldValue.serverTimestamp()
      ..['updatedAt'] = FieldValue.serverTimestamp();
    await doc.set(data);
    return doc.id;
  }

  Stream<List<Order>> _watch(String field, String uid) async* {
    final collection = _collection;
    if (collection == null) {
      yield const <Order>[];
      return;
    }
    try {
      yield* collection
          .where(field, isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map((snap) => snap.docs
              .map((d) {
                try {
                  return Order.fromMap(d.data(), docId: d.id);
                } catch (_) {
                  // A malformed order must not kill the whole list.
                  return null;
                }
              })
              .whereType<Order>()
              .toList());
    } catch (_) {
      yield const <Order>[];
    }
  }

  /// "My orders" for the buyer, newest first.
  Stream<List<Order>> watchOrdersForBuyer(String uid) =>
      _watch('buyerId', uid);

  /// Incoming orders for the agent, newest first.
  Stream<List<Order>> watchOrdersForAgent(String uid) =>
      _watch('agentId', uid);

  /// Moves an order to [status]. Only the transitions in the file
  /// doc comment are allowed, and only by the party listed there
  /// (the rules enforce the same). The current status is read
  /// first so an illegal move fails here with a clear error
  /// instead of a rules rejection. Throws when Firestore is
  /// unusable or the transition is not allowed.
  Future<void> updateOrderStatus(String orderId, String status) async {
    final collection = _collection;
    if (collection == null) {
      throw StateError('Firestore is not available.');
    }
    final uid = _auth?.currentUser?.uid;
    final isAdmin = _auth?.isAdmin ?? false;
    if (uid != null) {
      final snap = await collection.doc(orderId).get();
      final data = snap.data();
      if (data != null) {
        final from = data['status'] as String? ?? '';
        if (!canTransition(
          from: from,
          to: status,
          uid: uid,
          buyerId: data['buyerId'] as String? ?? '',
          agentId: data['agentId'] as String? ?? '',
          isAdmin: isAdmin,
        )) {
          throw StateError('Cannot move order from $from to $status.');
        }
      }
    }
    await collection.doc(orderId).update({
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Client-side mirror of the firestore.rules canTransition()
  /// function. The rules are the real enforcement; this only gives
  /// the UI a fast, readable error. Keep in sync with
  /// firestore.rules and backend-schema.md §2.4.
  static bool canTransition({
    required String from,
    required String to,
    required String uid,
    required String buyerId,
    required String agentId,
    required bool isAdmin,
  }) {
    // Terminal states have no outgoing transition.
    if (from == 'completed' || from == 'cancelled' || from == 'refunded') {
      return false;
    }
    // Buyer marks "I paid" (buyer sent MMK to Gary's KPay).
    if (from == 'pending_payment' && to == 'paid' && uid == buyerId) {
      return true;
    }
    // Buyer or admin calls the trade off before payment.
    if (from == 'pending_payment' &&
        to == 'cancelled' &&
        (uid == buyerId || isAdmin)) {
      return true;
    }
    // Admin confirms receipt, tells the agent to send.
    if (from == 'paid' && to == 'confirmed' && isAdmin) return true;
    // Agent sends the foreign currency / delivers the account.
    if (from == 'confirmed' && to == 'agent_sent' && uid == agentId) {
      return true;
    }
    // Buyer confirms receipt — escrow released.
    if (from == 'agent_sent' && to == 'completed' && uid == buyerId) {
      return true;
    }
    // Any participant may open a dispute while the trade is open.
    if ((from == 'pending_payment' ||
            from == 'paid' ||
            from == 'confirmed' ||
            from == 'agent_sent') &&
        to == 'disputed' &&
        (uid == buyerId || uid == agentId || isAdmin)) {
      return true;
    }
    // Admin resolves a dispute.
    if (from == 'disputed' &&
        (to == 'completed' || to == 'cancelled' || to == 'refunded') &&
        isAdmin) {
      return true;
    }
    // Admin may cancel an open trade at any point.
    if ((from == 'paid' || from == 'confirmed') &&
        to == 'cancelled' &&
        isAdmin) {
      return true;
    }
    return false;
  }
}
