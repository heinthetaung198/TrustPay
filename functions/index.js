// TrustPay automated order notifications — Cloud Functions v2.
//
// Gary approved 2026-12-15. Project monaddailynews (Blaze).
// Cost control: maxInstances capped low, FCM is free, and
// invocations at TrustPay scale sit far inside the 2M/month
// no-cost quota. A Google Cloud budget alert should also be
// set on the billing account (console step, not code).
//
// Triggers:
//   orders/{orderId} created          -> agent + admin
//   chats/{orderId}/messages created  -> other participants
//   orders/{orderId} status changed   -> per-transition set
//                                        (incl. admin Close)
// Tokens: fcmTokens/{uid}.token (one per user, stored by the
// client). Dead tokens FCM rejects are pruned. Event-id guard
// docs stop at-least-once trigger redelivery double-sending.
// No secrets in code: Admin SDK uses the function's own
// service account.

"use strict";

const {setGlobalOptions, logger} = require("firebase-functions/v2");
const {
  onDocumentCreated,
  onDocumentUpdated,
} = require("firebase-functions/v2/firestore");
const admin = require("firebase-admin");
const logic = require("./lib/logic");

setGlobalOptions({
  region: "asia-southeast1", // same region as Firestore
  maxInstances: 3, // cost cap; TrustPay volume is tiny
  memory: "256MiB",
  timeoutSeconds: 30,
});

admin.initializeApp();
const db = admin.firestore();

const ADMIN_EMAIL = "arn0ld190487@gmail.com";
let adminUidsCache = null;
let adminUidsCachedAt = 0;

async function adminUids() {
  const now = Date.now();
  if (adminUidsCache && now - adminUidsCachedAt < 10 * 60 * 1000) {
    return adminUidsCache;
  }
  const uids = new Set();
  try {
    const byRole = await db
      .collection("users")
      .where("role", "==", "admin")
      .limit(10)
      .get();
    byRole.forEach((doc) => uids.add(doc.id));
    if (uids.size === 0) {
      const byEmail = await db
        .collection("users")
        .where("email", "==", ADMIN_EMAIL)
        .limit(1)
        .get();
      byEmail.forEach((doc) => uids.add(doc.id));
    }
  } catch (err) {
    logger.warn("admin lookup failed", {code: err && err.code});
  }
  adminUidsCache = [...uids];
  adminUidsCachedAt = now;
  return adminUidsCache;
}

/// At-least-once delivery guard: first writer wins, redelivered
/// events for the same trigger invocation send nothing twice.
async function claimEvent(eventId) {
  if (!eventId) return true;
  const ref = db.collection("notificationEvents").doc(String(eventId));
  try {
    await ref.create({
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return true;
  } catch (err) {
    if (err && err.code === 6) return false; // ALREADY_EXISTS
    logger.warn("event guard failed, sending anyway", {
      code: err && err.code,
    });
    return true;
  }
}

async function tokensFor(uids) {
  const entries = await Promise.all(
    logic.uniqUids(uids).map(async (uid) => {
      try {
        const snap = await db.collection("fcmTokens").doc(uid).get();
        const token = snap.exists ? snap.get("token") : null;
        return logic.isDeliverableToken(token) ? {uid, token} : null;
      } catch (err) {
        logger.warn("token read failed", {code: err && err.code});
        return null;
      }
    })
  );
  return entries.filter(Boolean);
}

async function pruneToken(uid, token) {
  try {
    const ref = db.collection("fcmTokens").doc(uid);
    const snap = await ref.get();
    // Only delete if the stored token is still the dead one —
    // the user may have re-registered a fresh token since.
    if (snap.exists && snap.get("token") === token) {
      await ref.delete();
    }
  } catch (err) {
    logger.warn("token prune failed", {code: err && err.code});
  }
}

async function notify(recipientUids, type, orderId, order, extra) {
  const targets = await tokensFor(recipientUids);
  if (targets.length === 0) {
    logger.info("notify: no deliverable tokens", {type, orderId});
    return;
  }
  const note = logic.notificationFor(type, order, extra);
  const message = {
    tokens: targets.map((t) => t.token),
    notification: {title: note.title, body: note.body},
    data: {
      url: logic.deepLink(orderId),
      orderId: String(orderId || ""),
      type,
      // Tag travels in data too so the service worker can
      // reuse it for data-only messages.
      tag: logic.notificationTag(type, orderId),
    },
    // Urgency high + vibrate + renotify + silent:false so
    // the phone rings/buzzes (default sound; web push has
    // no custom-sound option). See logic.webPushConfig.
    webpush: logic.webPushConfig(type, orderId, note),
  };
  const result = await admin.messaging().sendEachForMulticast(message);
  logger.info("notify sent", {
    type,
    orderId,
    success: result.successCount,
    failure: result.failureCount,
  });
  await Promise.all(
    result.responses.map((resp, i) => {
      if (!resp.success && logic.shouldPrune(resp.error && resp.error.code)) {
        return pruneToken(targets[i].uid, targets[i].token);
      }
      return null;
    })
  );
}

exports.notifyNewOrder = onDocumentCreated(
  "orders/{orderId}",
  async (event) => {
    const order = event.data && event.data.data();
    if (!order) return;
    if (!(await claimEvent(event.id))) return;
    const recipients = logic.newOrderRecipients(order, await adminUids());
    await notify(recipients, "new_order", event.params.orderId, order);
  }
);

exports.notifyNewMessage = onDocumentCreated(
  "chats/{orderId}/messages/{messageId}",
  async (event) => {
    const msg = event.data && event.data.data();
    if (!msg || msg.isSystem === true) return;
    if (!(await claimEvent(event.id))) return;
    const orderId = event.params.orderId;
    const orderSnap = await db.collection("orders").doc(orderId).get();
    if (!orderSnap.exists) return;
    const order = orderSnap.data();
    const recipients = logic.messageRecipients(
      order,
      await adminUids(),
      msg.senderId
    );
    await notify(recipients, "new_message", orderId, order, {
      senderName: msg.senderName,
      text: msg.text,
    });
  }
);

exports.notifyOrderStatus = onDocumentUpdated(
  "orders/{orderId}",
  async (event) => {
    const before = event.data && event.data.before.data();
    const after = event.data && event.data.after.data();
    if (!before || !after || before.status === after.status) return;
    if (!(await claimEvent(event.id))) return;
    const recipients = logic.statusRecipients(
      after,
      await adminUids(),
      before.status,
      after.status
    );
    await notify(recipients, "status", event.params.orderId, after, {
      to: after.status,
    });
  }
);
