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
//                                        (incl. admin Close,
//                                        window expiry cancel)
//   pings/{pingId} created            -> other participants
//                                        (chat bell, 5-min
//                                        cooldown)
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
const {onRequest} = require("firebase-functions/v2/https");
const {defineSecret} = require("firebase-functions/params");
const admin = require("firebase-admin");
const logic = require("./lib/logic");

// Telegram bot secrets (Secret Manager, set at go-live —
// never in code/repo): the BotFather token and the webhook
// secret_token Telegram echoes in a header on every update.
const telegramBotToken = defineSecret("TELEGRAM_BOT_TOKEN");
const telegramWebhookSecret = defineSecret("TELEGRAM_WEBHOOK_SECRET");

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
  // Per-device docs (fcmTokens/{uid}/devices/*) plus the
  // legacy single-token doc, deduped by token. Device entries
  // first so dead-token pruning removes the device doc.
  const perUser = await Promise.all(
    logic.uniqUids(uids).map(async (uid) => {
      const entries = [];
      try {
        const devices = await db
          .collection("fcmTokens")
          .doc(uid)
          .collection("devices")
          .limit(20)
          .get();
        devices.forEach((doc) =>
          entries.push({uid, token: doc.get("token"), deviceId: doc.id})
        );
        const snap = await db.collection("fcmTokens").doc(uid).get();
        if (snap.exists) entries.push({uid, token: snap.get("token")});
      } catch (err) {
        logger.warn("token read failed", {code: err && err.code});
      }
      return entries;
    })
  );
  return logic.dedupeTokenEntries(perUser.flat());
}

async function pruneToken(entry) {
  try {
    const base = db.collection("fcmTokens").doc(entry.uid);
    const ref = entry.deviceId
      ? base.collection("devices").doc(entry.deviceId)
      : base;
    const snap = await ref.get();
    // Only delete if the stored token is still the dead one —
    // the user may have re-registered a fresh token since.
    if (snap.exists && snap.get("token") === entry.token) {
      await ref.delete();
    }
  } catch (err) {
    logger.warn("token prune failed", {code: err && err.code});
  }
}

/// Bot token, or null when the secret is not set yet
/// (Telegram simply stays off until go-live sets it).
function botToken() {
  try {
    const value = telegramBotToken.value();
    return value && value.trim() ? value.trim() : null;
  } catch (_) {
    return null;
  }
}

/// One Bot API call. Returns {ok, status, description};
/// never throws and never logs the token or chat id.
async function telegramApi(method, payload) {
  const token = botToken();
  if (!token) return {ok: false, status: 0, description: "no token"};
  try {
    const res = await fetch(
      `https://api.telegram.org/bot${token}/${method}`,
      {
        method: "POST",
        headers: {"Content-Type": "application/json"},
        body: JSON.stringify(payload),
      }
    );
    const body = await res.json().catch(() => ({}));
    return {
      ok: res.ok && body.ok === true,
      status: res.status,
      description: body.description || "",
    };
  } catch (err) {
    return {ok: false, status: 0, description: String(err && err.message)};
  }
}

async function telegramLinksFor(uids) {
  const links = {};
  await Promise.all(
    logic.uniqUids(uids).map(async (uid) => {
      try {
        const snap = await db.collection("telegramLinks").doc(uid).get();
        if (snap.exists) links[uid] = snap.get("chatId");
      } catch (err) {
        logger.warn("telegram link read failed", {code: err && err.code});
      }
    })
  );
  return links;
}

/// Same alert to linked Telegram chats. Failures are logged
/// and never break the FCM send; a blocked/dead chat removes
/// its link so we stop sending to it.
async function notifyTelegram(recipientUids, type, orderId, order, extra) {
  if (!botToken()) return;
  const targets = logic.telegramTargets(
    recipientUids,
    await telegramLinksFor(recipientUids)
  );
  if (targets.length === 0) return;
  const msg = logic.telegramMessageFor(type, orderId, order, extra);
  let success = 0;
  await Promise.all(
    targets.map(async ({uid, chatId}) => {
      const res = await telegramApi("sendMessage", {
        chat_id: chatId,
        text: msg.text,
        reply_markup: msg.reply_markup,
      });
      if (res.ok) {
        success++;
      } else {
        logger.warn("telegram send failed", {
          type,
          status: res.status,
        });
        if (logic.shouldRemoveTelegramLink(res.status, res.description)) {
          try {
            await db.collection("telegramLinks").doc(uid).delete();
          } catch (_) {}
        }
      }
    })
  );
  logger.info("telegram notify sent", {
    type,
    orderId,
    success,
    failure: targets.length - success,
  });
}

async function notify(recipientUids, type, orderId, order, extra) {
  // Telegram first-class alongside FCM: even with no FCM
  // token, a linked Telegram chat still gets the alert.
  await notifyTelegram(recipientUids, type, orderId, order, extra).catch(
    (err) => logger.warn("telegram notify failed", {code: err && err.code})
  );
  const targets = await tokensFor(recipientUids);
  if (targets.length === 0) {
    logger.info("notify: no deliverable tokens", {type, orderId});
    return;
  }
  // DATA-ONLY payload: the service worker displays it
  // (vibrate/silent:false/renotify/tag/icon there); relying
  // on SDK auto-display of a notification payload showed
  // nothing on Gary's phone despite FCM success. See
  // logic.messageFor.
  const message = {
    tokens: targets.map((t) => t.token),
    ...logic.messageFor(type, orderId, order, extra),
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
        return pruneToken(targets[i]);
      }
      return null;
    })
  );
}

exports.notifyNewOrder = onDocumentCreated(
  {document: "orders/{orderId}", secrets: [telegramBotToken]},
  async (event) => {
    const order = event.data && event.data.data();
    if (!order) return;
    if (!(await claimEvent(event.id))) return;
    const recipients = logic.newOrderRecipients(order, await adminUids());
    await notify(recipients, "new_order", event.params.orderId, order, {
      eventId: event.id,
    });
  }
);

exports.notifyNewMessage = onDocumentCreated(
  {
    document: "chats/{orderId}/messages/{messageId}",
    secrets: [telegramBotToken],
  },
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
      eventId: event.params.messageId,
    });
  }
);

exports.notifyOrderStatus = onDocumentUpdated(
  {document: "orders/{orderId}", secrets: [telegramBotToken]},
  async (event) => {
    const before = event.data && event.data.before.data();
    const after = event.data && event.data.after.data();
    if (!before || !after || before.status === after.status) return;
    if (!(await claimEvent(event.id))) return;
    // Account order cancelled/refunded (incl. total-30-min
    // expiry by whoever saw it first, who may not be able to
    // write the seller's listing): put
    // the listing back to active server-side. Only from
    // 'reserved' — never resurrect a sold listing.
    if (
      (after.status === "cancelled" || after.status === "refunded") &&
      after.type === "account" &&
      typeof after.listingId === "string" &&
      after.listingId
    ) {
      try {
        const listingRef = db
          .collection("accountListings")
          .doc(after.listingId);
        const listingSnap = await listingRef.get();
        if (listingSnap.exists &&
            listingSnap.get("status") === "reserved") {
          await listingRef.update({
            status: "active",
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }
      } catch (err) {
        logger.warn("account listing re-activate failed", {
          code: err && err.code,
        });
      }
    }
    // Account order completed (buyer tapped Received, or
    // admin Close): mark the listing sold server-side — the
    // buyer cannot write the seller's listing under rules.
    // Only from 'reserved'.
    if (
      after.status === "completed" &&
      after.type === "account" &&
      typeof after.listingId === "string" &&
      after.listingId
    ) {
      try {
        const listingRef = db
          .collection("accountListings")
          .doc(after.listingId);
        const listingSnap = await listingRef.get();
        if (listingSnap.exists &&
            listingSnap.get("status") === "reserved") {
          await listingRef.update({
            status: "sold",
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }
      } catch (err) {
        logger.warn("account listing sold sync failed", {
          code: err && err.code,
        });
      }
    }
    const recipients = logic.statusRecipients(
      after,
      await adminUids(),
      before.status,
      after.status,
      after.cancelReason
    );
    await notify(recipients, "status", event.params.orderId, after, {
      to: after.status,
      from: before.status,
      cancelReason: after.cancelReason,
      eventId: event.id,
    });
  }
);


/// Chat bell ping (Gary 2026-12-19): pings/{id} created by a
/// participant -> FCM + Telegram to the other participants.
/// 5-minute cooldown per order + sender enforced here too
/// (client checks first for a clear UI answer).
exports.notifyPing = onDocumentCreated(
  {document: "pings/{pingId}", secrets: [telegramBotToken]},
  async (event) => {
    const ping = event.data && event.data.data();
    if (!ping || !ping.orderId || !ping.senderId) return;
    if (!(await claimEvent(event.id))) return;
    const orderSnap = await db.collection("orders").doc(ping.orderId).get();
    if (!orderSnap.exists) return;
    const order = orderSnap.data();
    const recipients = logic.pingRecipients(
      order,
      await adminUids(),
      ping.senderId
    );
    if (recipients.length === 0) return;
    // Cooldown: earlier pings from same sender on same order.
    const nowMs = ping.createdAt && ping.createdAt.toMillis
      ? ping.createdAt.toMillis()
      : Date.now();
    try {
      const earlier = await db
        .collection("pings")
        .where("orderId", "==", ping.orderId)
        .get();
      const previousMs = [];
      earlier.forEach((doc) => {
        if (doc.id === event.params.pingId) return;
        const d = doc.data();
        if (d.senderId !== ping.senderId) return;
        if (d.createdAt && d.createdAt.toMillis) {
          previousMs.push(d.createdAt.toMillis());
        }
      });
      if (logic.pingOnCooldown(previousMs, nowMs)) {
        logger.info("ping suppressed by cooldown", {
          orderId: ping.orderId,
        });
        return;
      }
    } catch (err) {
      logger.warn("ping cooldown check failed, sending anyway", {
        code: err && err.code,
      });
    }
    await notify(recipients, "ping", ping.orderId, order, {
      eventId: event.params.pingId,
    });
  }
);

/// Telegram webhook: handles "/start <code>" from the
/// Profile Connect Telegram link. Validates the secret_token
/// header Telegram was configured with (setWebhook), checks
/// the one-time code (unexpired, unused), saves the chat id
/// under the code owner's uid, marks the code used, and
/// replies in Telegram. Anything else gets a short bilingual
/// pointer back to TrustPay Profile. Always answers 200 to
/// Telegram for handled updates so it does not retry.
exports.telegramWebhook = onRequest(
  {secrets: [telegramBotToken, telegramWebhookSecret]},
  async (req, res) => {
    let expected = null;
    try {
      expected = telegramWebhookSecret.value();
    } catch (_) {}
    if (
      !expected ||
      req.get("x-telegram-bot-api-secret-token") !== expected
    ) {
      res.status(403).send("forbidden");
      return;
    }
    const message = req.body && req.body.message;
    const chatId = message && message.chat && message.chat.id;
    if (!message || typeof chatId !== "number") {
      res.status(200).send("ok");
      return;
    }
    const reply = (text) =>
      telegramApi("sendMessage", {chat_id: chatId, text});
    const code = logic.parseStartCode(message.text);
    if (!code) {
      await reply(
        "TrustPay ချိတ်ရန် App ရဲ့ Profile ထဲက Connect Telegram ကို " +
          "နှိပ်ပါ။ / To connect, tap Connect Telegram in your " +
          "TrustPay Profile."
      );
      res.status(200).send("ok");
      return;
    }
    const codeRef = db.collection("telegramLinkCodes").doc(code);
    const snap = await codeRef.get();
    const status = logic.linkCodeStatus(
      snap.exists ? snap.data() : null,
      Date.now()
    );
    if (status !== "ok") {
      await reply(
        "ဒီ link က သက်တမ်းကုန်/သုံးပြီးသား ဖြစ်နေပါပြီ။ " +
          "TrustPay Profile ကနေ အသစ် ပြန်ချိတ်ပါ။ / This link " +
          "is expired or already used. Connect again from your " +
          "TrustPay Profile."
      );
      res.status(200).send("ok");
      return;
    }
    const uid = snap.get("uid");
    const username =
      message.from && typeof message.from.username === "string"
        ? message.from.username
        : null;
    await db
      .collection("telegramLinks")
      .doc(uid)
      .set({
        chatId,
        username,
        linkedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    await codeRef.update({used: true});
    logger.info("telegram linked", {uid});
    await reply(
      "TrustPay ချိတ်ဆက်ပြီးပါပြီ ✅ အော်ဒါ အကြောင်းကြားချက်တွေ " +
        "ဒီမှာ ရောက်လာပါမယ်။ / TrustPay connected ✅ Order " +
        "alerts will arrive here."
    );
    res.status(200).send("ok");
  }
);
