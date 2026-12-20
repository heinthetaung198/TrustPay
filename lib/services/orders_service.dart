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
//   expirable -> cancelled        (any participant/admin once
//                                  the order window expires:
//                                  money 30 min, account 2 hours;
//                                  paid/disputed NEVER auto-
//                                  cancel — admin close only,
//                                  Gary 2026-12-19)
//   pending_payment -> paid        (buyer)
//   pending_payment -> cancelled  (buyer or admin)
//   paid -> confirmed             (admin)
//   confirmed -> agent_sent       (agent)
//   agent_sent -> completed       (buyer)
//   any open -> completed         (admin close, after trade done)
//   paid/confirmed/agent_sent -> disputed
//                                 (buyer, agent or admin —
//                                  only AFTER payment; a
//                                  pre-payment dispute froze
//                                  auto-cancel and could pin
//                                  an account listing reserved
//                                  forever, re-audit 2026-12-20.
//                                  Before payment the exits are
//                                  agent reject / buyer cancel /
//                                  expiry.)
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

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;

import '../data.dart';
import 'auth_service.dart';
import 'stream_limits.dart';
import 'ttl.dart';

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
    // Cap: newest kOrdersLimit orders (queries orderBy
    // createdAt desc). Older orders leave Orders/History,
    // Profile totals and badge listeners — see
    // stream_limits.dart. No pagination yet.
    return query.limit(kOrdersLimit).snapshots().map((snap) => snap.docs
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

  /// Live single-order stream for the escrow screen: status
  /// changes made by ANOTHER participant (admin close, agent
  /// confirm/reject, expiry cancel) must reach everyone already
  /// in the chat immediately — Gary 2026-12-19 (admin close
  /// locked only admin's chat; buyer/agent stayed typeable).
  /// Null when the doc is gone / Firestore unavailable.
  Stream<Order?> watchOrder(String orderId) {
    final collection = _collection;
    if (collection == null) return Stream.value(null);
    return collection.doc(orderId).snapshots().map((snap) {
      final data = snap.data();
      if (data == null) return null;
      try {
        return Order.fromMap(data, docId: snap.id);
      } catch (_) {
        return null;
      }
    });
  }

  /// Moves an order to [status]. Only the transitions in the file
  /// doc comment are allowed, and only by the party listed there
  /// (the rules enforce the same). The current status is read
  /// first so an illegal move fails here with a clear error
  /// instead of a rules rejection. Throws when Firestore is
  /// unusable or the transition is not allowed.
  Future<void> updateOrderStatus(String orderId, String status,
      {String? cancelReason}) async {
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
          orderWindowExpired: cancelReason == 'expired' &&
              isOrderWindowExpired(
                  (data['createdAt'] as Timestamp?)?.toDate(),
                  type: data['type'] as String? ?? 'money'),
        )) {
          throw StateError('Cannot move order from $from to $status.');
        }
      }
    }
    // Account orders: the listing sync (completed -> sold,
    // cancelled/refunded -> active, reserve stamps cleared) is
    // done ONLY by the notifyOrderStatus Cloud Function via the
    // Admin SDK, guarded by reservedBy == buyer. The client must
    // NOT batch a listing write here: the rules lock the seller
    // out while reserved, so a seller-reject batch would fail
    // atomically and block the reject itself — and a buyer has
    // no listing write at all. This single status update is the
    // whole client write for buyer Received, admin Close, seller
    // reject and expiry cancel alike; the function flips the
    // listing when it sees the status change.
    await collection.doc(orderId).update({
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
      if (cancelReason != null) 'cancelReason': cancelReason,
    });
  }


  /// Statuses still in play.
  static const Set<String> openStatuses = {
    'pending_agent',
    'pending_payment',
    'paid',
    'confirmed',
    'agent_sent',
    'disputed',
  };

  static bool isOpenStatus(String status) =>
      openStatuses.contains(status);

  /// Statuses that auto-cancel when the order window expires
  /// (Gary 2026-12-19 step buttons): ONLY before the buyer
  /// marks paid. From 'paid' on (paid/confirmed/agent_sent/
  /// disputed) the timer can never cancel — escrow money may
  /// already be with Gary / credentials handed over — only
  /// Admin Gary closes the order.
  static const Set<String> expirableStatuses = {
    'pending_agent',
    'pending_payment',
  };

  static bool isExpirableStatus(String status) =>
      expirableStatuses.contains(status);

  /// Total lifetime before auto-cancel, by order type: money
  /// trades 30 minutes, account handover (recovery email,
  /// password, 2FA, device logout, Owner role) 2 hours.
  static const moneyOrderWindow = Duration(minutes: 30);
  static const accountOrderWindow = Duration(hours: 2);

  /// Back-compat alias (money window).
  static const orderWindow = moneyOrderWindow;

  static Duration orderWindowForType(String? type) =>
      type == 'account' ? accountOrderWindow : moneyOrderWindow;

  /// Ping cooldown per order + sender (Gary 2026-12-19).
  static const pingCooldown = Duration(minutes: 5);

  /// When an order created at [createdAt] expires.
  static DateTime? orderDeadline(DateTime? createdAt,
          {String? type = 'money'}) =>
      createdAt?.add(orderWindowForType(type));

  /// Test seam: freeze 'now' so countdown goldens are stable.
  @visibleForTesting
  static DateTime? debugNow;

  static bool isOrderWindowExpired(DateTime? createdAt,
      {DateTime? now, String? type = 'money'}) {
    final deadline = orderDeadline(createdAt, type: type);
    if (deadline == null) return false;
    return !(now ?? debugNow ?? DateTime.now()).isBefore(deadline);
  }

  /// Remaining order time, clamped at zero; null when the
  /// creation time is not known yet (optimistic landing).
  static Duration? orderRemaining(DateTime? createdAt,
      {DateTime? now, String? type = 'money'}) {
    final deadline = orderDeadline(createdAt, type: type);
    if (deadline == null) return null;
    final left = deadline.difference(now ?? debugNow ?? DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Countdown text, rounding UP so a fresh order reads
  /// 30:00 / 2:00:00 (not 29:59 / 1:59:59) for its first
  /// second. 'mm:ss' under an hour, 'h:mm:ss' at/above it.
  static String formatCountdown(Duration left) {
    final secs = (left.inMilliseconds / 1000)
        .ceil()
        .clamp(0, accountOrderWindow.inSeconds);
    final ss = (secs % 60).toString().padLeft(2, '0');
    if (secs >= 3600) {
      final h = secs ~/ 3600;
      final mm = ((secs % 3600) ~/ 60).toString().padLeft(2, '0');
      return '$h:$mm:$ss';
    }
    final mm = (secs ~/ 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  /// Auto-cancel [order] if it is in an expirable status past
  /// its window (money 30 min / account 2 hours; only
  /// pending_agent/pending_payment — paid onward never). Called by any participant
  /// viewing the escrow chat and when the Orders list loads —
  /// whoever sees it first cancels it (the rules verify the
  /// elapsed time, and the status function notifies everyone
  /// and returns an account listing to active). Returns true
  /// when this call cancelled it. Never throws: a race (agent
  /// confirmed first, someone else cancelled) is a no-op.
  Future<bool> expireOrderIfNeeded(Order order) async {
    if (!isExpirableStatus(order.status) || order.id.isEmpty) {
      return false;
    }
    if (!isOrderWindowExpired(order.createdAt, type: order.type)) {
      return false;
    }
    try {
      await updateOrderStatus(order.id, 'cancelled',
          cancelReason: 'expired');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Real chat ping (Gary 2026-12-19: the bell was local-only,
  /// nothing arrived). Writes pings/{id}; the notifyPing Cloud
  /// Function sends FCM + Telegram to the OTHER participants.
  /// 5-minute cooldown per order + sender, checked here for a
  /// clear UI answer and again in the function. Returns
  /// 'sent' or 'cooldown'; throws on real failure so the UI
  /// can say so — never a fake success.
  Future<String> sendPing(String orderId) async {
    final db = _db;
    final uid = _auth?.uid;
    if (db == null || uid == null || orderId.isEmpty) {
      throw StateError('Ping is not available.');
    }
    // Single-filter query (no composite index needed); the
    // sender + recency filter happens here.
    final recent = await db
        .collection('pings')
        .where('orderId', isEqualTo: orderId)
        .limit(kPingLookupLimit)
        .get();
    for (final doc in recent.docs) {
      if (doc.data()['senderId'] != uid) continue;
      final at =
          (doc.data()['createdAt'] as Timestamp?)?.toDate();
      if (at != null &&
          DateTime.now().difference(at) < pingCooldown) {
        return 'cooldown';
      }
    }
    // Exactly these four keys (rules hasOnly): expiresAt is
    // the ~30d TTL stamp so ping docs self-delete (M1).
    await db.collection('pings').add({
      'orderId': orderId,
      'senderId': uid,
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': ttlExpiresAt(),
    });
    return 'sent';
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
    bool orderWindowExpired = false,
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
    // Order window expired (money 30 min / account 2 hours,
    // Gary 2026-12-19): any participant or admin may cancel an
    // expirable order (pending_agent/pending_payment only).
    // Paid onward never auto-cancels — admin close only. The rules enforce the actual elapsed time
    // server-side (request.time vs createdAt + type window),
    // so this flag alone cannot cancel early.
    if (isExpirableStatus(from) &&
        to == 'cancelled' &&
        orderWindowExpired &&
        (uid == buyerId || uid == agentId || isAdmin)) {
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
    // Any participant may open a dispute only AFTER payment
    // (paid/confirmed/agent_sent). Pre-payment there is
    // nothing to dispute yet and disputing froze expiry
    // auto-cancel (re-audit dispute freeze).
    if ((from == 'paid' ||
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
