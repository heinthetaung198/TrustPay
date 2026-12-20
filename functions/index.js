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
//
// Security (audit 2026-12-19 area B): admin resolved by email
// via Firebase Auth only (H5); Telegram code redemption in a
// transaction + constant-time webhook secret compare (H2);
// account listing sold/reactivate guarded by seller +
// reserved state (C2); claim docs carry status + expiresAt
// and are released on send failure so redelivery can retry
// (M1 — enable a Firestore TTL policy on
// notificationEvents.expiresAt in the console; code alone
// cannot); per-sender hourly notification caps counted over
// claim docs (H3); new-order economics validated and
// suspicious orders flagged to admin (C2 defense-in-depth).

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

// H5: admin = the ADMIN_EMAILS allowlist, resolved through
// Firebase Auth (authoritative email -> uid). The users
// collection is NOT consulted: a wrong/forged role:'admin'
// (or email) field there must not receive admin alerts.
let adminUidsCache = null;
let adminUidsCacheExpiresAt = 0;

async function adminUids() {
  const now = Date.now();
  if (adminUidsCache && now < adminUidsCacheExpiresAt) {
    return adminUidsCache;
  }
  const uids = [];
  for (const email of logic.ADMIN_EMAILS) {
    try {
      const user = await admin.auth().getUserByEmail(email);
      if (user && user.uid) uids.push(user.uid);
    } catch (err) {
      logger.warn("admin lookup failed", {code: err && err.code});
    }
  }
  adminUidsCache = logic.uniqUids(uids);
  // Cache success 10 min; an empty result (transient Auth
  // failure) only 60s so admin alerts recover quickly.
  adminUidsCacheExpiresAt =
    now + (adminUidsCache.length > 0 ? 10 * 60 * 1000 : 60 * 1000);
  return adminUidsCache;
}

/// At-least-once delivery guard (M1): first writer wins,
/// redelivered events send nothing twice. The claim carries
/// status/claimedAtMs/expiresAt (TTL) plus sender/type/hour
/// metadata the rate limiter counts. Returns the claim ref,
/// `true` when there is no event id / the guard itself failed
/// (send anyway, as before), or `false` for a duplicate.
/// Callers MUST completeClaim() after a successful/suppressed
/// send and releaseClaim() + rethrow on send failure, so a
/// failed alert is retried on redelivery instead of lost.
async function claimEvent(eventId, meta) {
  if (!eventId) return true;
  const ref = db.collection("notificationEvents").doc(String(eventId));
  const nowMs = Date.now();
  const m = meta || {};
  try {
    await ref.create({
      status: "processing",
      type: typeof m.type === "string" ? m.type : "",
      senderId: typeof m.senderId === "string" ? m.senderId : "",
      orderId: typeof m.orderId === "string" ? m.orderId : "",
      hourBucket: logic.hourBucketFor(nowMs),
      claimedAtMs: nowMs,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      expiresAt: admin.firestore.Timestamp.fromMillis(
        nowMs + logic.CLAIM_TTL_MS
      ),
    });
    return ref;
  } catch (err) {
    if (err && err.code === 6) {
      // ALREADY_EXISTS: duplicate, unless the earlier attempt
      // died mid-send and its claim is stale (takeover).
      try {
        const tookOver = await db.runTransaction(async (tx) => {
          const snap = await tx.get(ref);
          if (!snap.exists) return false;
          if (logic.claimDecision(snap.data(), Date.now()) !==
              "takeover") {
            return false;
          }
          tx.update(ref, {
            status: "processing",
            claimedAtMs: Date.now(),
            attempts: admin.firestore.FieldValue.increment(1),
          });
          return true;
        });
        return tookOver ? ref : false;
      } catch (txErr) {
        logger.warn("event guard takeover failed", {
          code: txErr && txErr.code,
        });
        return false;
      }
    }
    logger.warn("event guard failed, sending anyway", {
      code: err && err.code,
    });
    return true;
  }
}

/// Mark a claim finished ('completed', 'rate_limited',
/// 'suppressed_cooldown', ...). Failure to mark is logged
/// only — the alert already went out, and the stale-claim
/// takeover bounds the damage.
async function completeClaim(claim, status) {
  if (!claim || claim === true) return;
  try {
    await claim.update({
      status: status || "completed",
      completedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  } catch (err) {
    logger.warn("event guard complete failed", {code: err && err.code});
  }
}

/// Delete a claim after a send failure so trigger redelivery
/// retries the alert (M1). Note a partially delivered alert
/// (e.g. Telegram sent, FCM threw) may repeat on retry —
/// at-least-once, same as the triggers themselves.
async function releaseClaim(claim) {
  if (!claim || claim === true) return;
  try {
    await claim.delete();
  } catch (err) {
    logger.warn("event guard release failed", {code: err && err.code});
  }
}

/// Run `fn` under a claim: returns false for a duplicate
/// event; on success completes the claim with fn's returned
/// status (default 'completed'); on throw releases the claim
/// and rethrows so the platform redelivers.
async function withClaim(eventId, meta, fn) {
  const claim = await claimEvent(eventId, meta);
  if (claim === false) return false;
  try {
    const status = await fn();
    await completeClaim(claim, status);
    return true;
  } catch (err) {
    await releaseClaim(claim);
    throw err;
  }
}

/// H3: has this sender exceeded the hourly notification cap
/// for this type? Counts this hour's claim docs (including
/// the current event's, created before this check). Equality
/// filters only, ids only via select(), capped read at
/// cap+1. Fails open: a counting error must not silence
/// legitimate order alerts.
async function overRateLimit(type, senderId) {
  const cap = logic.NOTIFY_RATE_LIMITS[type];
  if (!cap || typeof senderId !== "string" || !senderId) return false;
  try {
    const snap = await db
      .collection("notificationEvents")
      .where("senderId", "==", senderId)
      .where("type", "==", type)
      .where("hourBucket", "==", logic.hourBucketFor(Date.now()))
      .select()
      .limit(cap + 1)
      .get();
    return logic.isOverRateLimit(type, snap.size);
  } catch (err) {
    logger.warn("rate limit check failed, sending anyway", {
      code: err && err.code,
    });
    return false;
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

/// C2 defense-in-depth: fetch the listing (+ agent user doc
/// for money orders) and validate economics/linkage. A fetch
/// ERROR leaves that side unchecked (undefined) rather than
/// flagging a possibly-legit order; a missing doc flags.
async function validateNewOrder(order) {
  const context = {};
  const listingId =
    typeof order.listingId === "string" ? order.listingId : "";
  if (listingId) {
    try {
      const snap = await db
        .collection(
          order.type === "account" ? "accountListings" : "listings"
        )
        .doc(listingId)
        .get();
      context.listing = snap.exists ? snap.data() : null;
    } catch (err) {
      logger.warn("order validation listing read failed", {
        code: err && err.code,
      });
    }
  }
  if (order.type !== "account" &&
      typeof order.agentId === "string" && order.agentId) {
    try {
      const snap = await db.collection("users").doc(order.agentId).get();
      context.agentUser = snap.exists ? snap.data() : null;
    } catch (err) {
      logger.warn("order validation agent read failed", {
        code: err && err.code,
      });
    }
  }
  return logic.validateOrderEconomics(order, context);
}

/// Persist a suspicious-order flag for admin review. Never
/// blocks the notification; failure is logged only.
async function flagOrder(orderId, order, issues) {
  try {
    await db.collection("orderFlags").doc(String(orderId)).set(
      {
        orderId: String(orderId),
        buyerId: typeof order.buyerId === "string" ? order.buyerId : "",
        agentId: typeof order.agentId === "string" ? order.agentId : "",
        listingId:
          typeof order.listingId === "string" ? order.listingId : "",
        type: typeof order.type === "string" ? order.type : "",
        // Accumulate across flags (creation + later sync
        // block) instead of overwriting the first verdict.
        issues: admin.firestore.FieldValue.arrayUnion(...issues),
        exchangeMmk: order.exchangeMmk ?? null,
        feeMmk: order.feeMmk ?? null,
        totalMmk: order.totalMmk ?? null,
        lastFlaggedAt: admin.firestore.FieldValue.serverTimestamp(),
        expiresAt: admin.firestore.Timestamp.fromMillis(
          Date.now() + 180 * 24 * 60 * 60 * 1000
        ),
      },
      {merge: true}
    );
  } catch (err) {
    logger.warn("order flag write failed", {code: err && err.code});
  }
}

exports.notifyNewOrder = onDocumentCreated(
  {document: "orders/{orderId}", secrets: [telegramBotToken]},
  async (event) => {
    const order = event.data && event.data.data();
    if (!order) return;
    const orderId = event.params.orderId;
    await withClaim(
      event.id,
      {type: "new_order", senderId: order.buyerId, orderId},
      async () => {
        const verdict = await validateNewOrder(order);
        if (!verdict.ok) {
          logger.warn("suspicious new order", {
            orderId,
            issues: verdict.issues,
          });
          await flagOrder(orderId, order, verdict.issues);
        }
        if (await overRateLimit("new_order", order.buyerId)) {
          logger.warn("new-order notifications rate limited", {orderId});
          return "rate_limited";
        }
        const admins = await adminUids();
        const recipients = logic.newOrderRecipients(order, admins);
        if (verdict.ok) {
          await notify(recipients, "new_order", orderId, order, {
            eventId: event.id,
          });
        } else {
          // Warning on the ADMIN copy only; agent/seller copy
          // stays clean. Verify totals before money moves.
          const warning =
            `⚠️ Suspicious order (${verdict.issues.join(", ")}) — ` +
            "verify totals before paying out.";
          const adminRecipients = recipients.filter((uid) =>
            admins.includes(uid)
          );
          const otherRecipients = recipients.filter(
            (uid) => !admins.includes(uid)
          );
          if (otherRecipients.length > 0) {
            await notify(otherRecipients, "new_order", orderId, order, {
              eventId: event.id,
            });
          }
          if (adminRecipients.length > 0) {
            await notify(adminRecipients, "new_order", orderId, order, {
              eventId: event.id,
              warning,
            });
          }
        }
        return "completed";
      }
    );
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
    const orderId = event.params.orderId;
    await withClaim(
      event.id,
      {type: "new_message", senderId: msg.senderId, orderId},
      async () => {
        const orderSnap = await db.collection("orders").doc(orderId).get();
        if (!orderSnap.exists) return "completed";
        if (await overRateLimit("new_message", msg.senderId)) {
          logger.warn("message notifications rate limited", {orderId});
          return "rate_limited";
        }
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
        return "completed";
      }
    );
  }
);

/// C2 guard: account order completed -> listing sold;
/// cancelled/refunded -> listing back to active. In a
/// transaction, and ONLY when logic.canSyncAccountListing
/// passes (listing still reserved, sellerId == order.agentId,
/// reservedBy/reservedOrderId match when present) — a crafted
/// order naming someone else's reserved listing flips
/// nothing and is flagged. Never resurrects a sold listing.
async function syncAccountListing(orderId, order) {
  const toStatus =
    order.status === "completed"
      ? "sold"
      : order.status === "cancelled" || order.status === "refunded"
        ? "active"
        : null;
  if (
    !toStatus ||
    order.type !== "account" ||
    typeof order.listingId !== "string" ||
    !order.listingId
  ) {
    return;
  }
  const listingRef = db.collection("accountListings").doc(order.listingId);
  try {
    const outcome = await db.runTransaction(async (tx) => {
      const snap = await tx.get(listingRef);
      if (!snap.exists) return "missing";
      const listing = snap.data();
      if (!logic.canSyncAccountListing({id: orderId, ...order}, listing)) {
        // Already in the target state (a redelivered event, or
        // a pre-hardening client batch sync) is benign;
        // anything else is a blocked flip.
        return listing.status === toStatus &&
            listing.sellerId === order.agentId
          ? "already"
          : "blocked";
      }
      tx.update(listingRef, {
        status: toStatus,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        // Reservation is over (sold or back to active): clear
        // the stamps so a stale reserver cannot linger on a
        // re-listed account or authorise a later flip.
        reservedBy: admin.firestore.FieldValue.delete(),
        reservedAt: admin.firestore.FieldValue.delete(),
        reservedOrderId: admin.firestore.FieldValue.delete(),
      });
      return "synced";
    });
    if (outcome === "blocked" || outcome === "missing") {
      logger.warn("account listing sync blocked", {orderId, outcome});
      await flagOrder(orderId, order, [`listing_sync_${outcome}`]);
    }
  } catch (err) {
    logger.warn("account listing sync failed", {code: err && err.code});
  }
}

exports.notifyOrderStatus = onDocumentUpdated(
  {document: "orders/{orderId}", secrets: [telegramBotToken]},
  async (event) => {
    const before = event.data && event.data.before.data();
    const after = event.data && event.data.after.data();
    if (!before || !after || before.status === after.status) return;
    const orderId = event.params.orderId;
    await withClaim(
      event.id,
      {type: "status", senderId: "", orderId},
      async () => {
        await syncAccountListing(orderId, after);
        const recipients = logic.statusRecipients(
          after,
          await adminUids(),
          before.status,
          after.status,
          after.cancelReason
        );
        await notify(recipients, "status", orderId, after, {
          to: after.status,
          from: before.status,
          cancelReason: after.cancelReason,
          eventId: event.id,
        });
        return "completed";
      }
    );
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
    await withClaim(
      event.id,
      {type: "ping", senderId: ping.senderId, orderId: ping.orderId},
      async () => {
        const orderSnap = await db
          .collection("orders")
          .doc(ping.orderId)
          .get();
        if (!orderSnap.exists) return "completed";
        const order = orderSnap.data();
        const recipients = logic.pingRecipients(
          order,
          await adminUids(),
          ping.senderId
        );
        if (recipients.length === 0) return "completed";
        // Cooldown (H3/M1): earlier ping claims from the same
        // sender on the same order, server-timed (claimedAtMs)
        // instead of the client-written ping.createdAt, which
        // a direct-API user could forge to bypass the cooldown
        // (audit H1). Equality filters + limit(50): bounded
        // read, no composite index, no unbounded pings scan.
        // Suppressed pings keep their claim, so the window
        // runs from the last attempt, as before.
        try {
          const earlier = await db
            .collection("notificationEvents")
            .where("senderId", "==", ping.senderId)
            .where("type", "==", "ping")
            .where("orderId", "==", ping.orderId)
            .select("claimedAtMs")
            .limit(50)
            .get();
          const previousMs = [];
          earlier.forEach((doc) => {
            if (doc.id === String(event.id)) return;
            const ms = doc.get("claimedAtMs");
            if (Number.isFinite(ms)) previousMs.push(ms);
          });
          if (logic.pingOnCooldown(previousMs, Date.now())) {
            logger.info("ping suppressed by cooldown", {
              orderId: ping.orderId,
            });
            return "suppressed_cooldown";
          }
        } catch (err) {
          logger.warn("ping cooldown check failed, sending anyway", {
            code: err && err.code,
          });
        }
        await notify(recipients, "ping", ping.orderId, order, {
          eventId: event.params.pingId,
        });
        return "completed";
      }
    );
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
      !logic.constantTimeEqual(
        req.get("x-telegram-bot-api-secret-token"),
        expected
      )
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
    const username =
      message.from && typeof message.from.username === "string"
        ? message.from.username
        : null;
    // H2: redeem in ONE transaction — check unused/unexpired,
    // write the link, mark used. Concurrent replay of the
    // same code serializes: the loser re-reads used:true and
    // links nothing (previously get-then-set could link two
    // chats to one code).
    let redeemedUid = null;
    try {
      redeemedUid = await db.runTransaction(async (tx) => {
        const snap = await tx.get(codeRef);
        const status = logic.linkCodeStatus(
          snap.exists ? snap.data() : null,
          Date.now()
        );
        if (status !== "ok") return null;
        const uid = snap.get("uid");
        tx.set(db.collection("telegramLinks").doc(uid), {
          chatId,
          username,
          linkedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.update(codeRef, {
          used: true,
          usedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        return uid;
      });
    } catch (err) {
      // Transient failure: 500 so Telegram retries the update
      // instead of the user losing the link silently.
      logger.warn("telegram code redemption failed", {
        code: err && err.code,
      });
      res.status(500).send("error");
      return;
    }
    if (!redeemedUid) {
      await reply(
        "ဒီ link က သက်တမ်းကုန်/သုံးပြီးသား ဖြစ်နေပါပြီ။ " +
          "TrustPay Profile ကနေ အသစ် ပြန်ချိတ်ပါ။ / This link " +
          "is expired or already used. Connect again from your " +
          "TrustPay Profile."
      );
      res.status(200).send("ok");
      return;
    }
    logger.info("telegram linked", {uid: redeemedUid});
    await reply(
      "TrustPay ချိတ်ဆက်ပြီးပါပြီ ✅ အော်ဒါ အကြောင်းကြားချက်တွေ " +
        "ဒီမှာ ရောက်လာပါမယ်။ / TrustPay connected ✅ Order " +
        "alerts will arrive here."
    );
    res.status(200).send("ok");
  }
);
