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
//   pending_agent -> pending_payment (agent/seller ONLY
//                                     confirms the price —
//                                     Gary 2026-12-18)
//   pending_agent -> cancelled    (agent/seller ONLY rejects;
//                                  admin uses Close instead)
//   pending_payment -> paid        (buyer)
//   pending_payment -> cancelled  (buyer or admin)
//   paid -> confirmed             (admin)
//   confirmed -> agent_sent       (agent)
//   agent_sent -> completed       (buyer)
//   any open -> completed         (admin close, after trade done)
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

  /// Creates orders/{id} with status 'pending_agent' (agent /
  /// seller must confirm the price before the buyer pays) and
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
        : (_auth?.uid ?? '');
    if (buyerId.isEmpty) {
      throw StateError('Sign in to place an order.');
    }
    final doc = collection.doc();
    final data = order
        .copyWith(
          id: doc.id,
          buyerId: buyerId,
          agentId: order.resolvedAgentId,
          status: 'pending_agent',
        )
        .toMap()
      ..['createdAt'] = FieldValue.serverTimestamp()
      ..['updatedAt'] = FieldValue.serverTimestamp();
    await doc.set(data);
    return doc.id;
  }

  // NOTE: no try/catch around the snapshot stream — a try/catch
  // around `yield*` does NOT catch stream errors, it only hid
  // them. Errors (permission-denied, missing index) must reach
  // the StreamBuilder's hasError so the UI can say so instead of
  // showing a misleading empty list. Only the null-Firestore
  // degraded case yields an empty list.
  //
  // Query provability under firestore.rules (orders read:
  // buyer / agent / admin): buyer and agent queries filter on
  // their own uid, and the admin query is unfiltered but
  // isAdmin() depends only on the auth email, so all three are
  // provable for exactly the roles that use them.
  Stream<List<Order>> _watchQuery(Query<Map<String, dynamic>>? query) {
    if (query == null) return Stream.value(const <Order>[]);
    return query.snapshots().map((snap) => snap.docs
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
  }

  Stream<List<Order>> _watch(String field, String uid) => _watchQuery(
      _collection
          ?.where(field, isEqualTo: uid)
          .orderBy('createdAt', descending: true));

  /// "My orders" for the buyer, newest first.
  Stream<List<Order>> watchOrdersForBuyer(String uid) =>
      _watch('buyerId', uid);

  /// Incoming orders for the agent, newest first.
  Stream<List<Order>> watchOrdersForAgent(String uid) =>
      _watch('agentId', uid);

  /// Every order, newest first — admin only (Admin Panel and the
  /// admin Orders tab). The rules allow the admin to read all
  /// orders, so the unfiltered query is provable for Gary's
  /// account and denied for everyone else (the error then
  /// surfaces via the StreamBuilder, not as an empty list).
  Stream<List<Order>> watchAllOrders() =>
      _watchQuery(_collection?.orderBy('createdAt', descending: true));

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
    final uid = _auth?.uid;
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
    // Account orders: keep the listing in step atomically in
    // one batch — admin Close -> listing sold; cancel/refund by
    // admin OR the seller rejecting at pending_agent -> listing
    // back to active. (Seller may write own listing per rules;
    // buyer moves never touch it.)
    Map<String, dynamic>? orderData;
    if (uid != null) {
      orderData =
          (await collection.doc(orderId).get()).data();
    }
    final actorIsSeller =
        uid != null && uid == (orderData?['agentId'] as String? ?? '');
    final listingSync = orderData != null &&
            orderData['type'] == 'account' &&
            (orderData['listingId'] as String? ?? '').isNotEmpty
        ? switch (status) {
            'completed' => isAdmin ? 'sold' : null,
            'cancelled' || 'refunded' =>
              (isAdmin || actorIsSeller) ? 'active' : null,
            _ => null,
          }
        : null;
    if (listingSync != null && _db != null) {
      final batch = _db!.batch();
      batch.update(collection.doc(orderId), {
        'status': status,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.update(
        _db!
            .collection('accountListings')
            .doc(orderData!['listingId'] as String),
        {
          'status': listingSync,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      );
      await batch.commit();
      return;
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
    // Agent/seller ONLY confirms the price (Gary 2026-12-18:
    // not admin, not buyer) — only then may the buyer pay.
    // Reject = agent/seller only cancels before any payment;
    // admin intervention is the Close button (-> completed).
    if (from == 'pending_agent' &&
        to == 'pending_payment' &&
        uid == agentId) {
      return true;
    }
    if (from == 'pending_agent' &&
        to == 'cancelled' &&
        uid == agentId) {
      return true;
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
    // Admin close: Gary is the central escrow holder, so after
    // the buy/sell is finished he may close any still-open order
    // straight to completed (the Close button in the escrow
    // chat). Terminal states were rejected above.
    if (to == 'completed' && isAdmin) return true;
    // Any participant may open a dispute while the trade is open.
    if ((from == 'pending_agent' ||
            from == 'pending_payment' ||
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
