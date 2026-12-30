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
//   boostChats/{uid}/messages created -> other side (user ->
//                                        admin, Admin reply ->
//                                        user), rate-capped
//   agentApplications/{uid} created   -> admin (name +
//                                        currencies), rate-capped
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
//
// Re-audit 2026-12-20 residuals: reserveAccountOrder is the
// only account reserve/order-create path (bare reserve
// closed, reservedOrderId binding everywhere, legacy
// reservations never auto-flip); dispute freeze is rules-side
// (paid onward only) and disputed orders flip no listing;
// Telegram linking is private-chat only with no silent link
// overwrite; ping cooldown reads the latest claim (ordered
// query + composite index, SECURITY.md); notification
// senderName is screened (never a stored "Admin Gary" from a
// non-admin); the suspicious-order admin warning is exempt
// from the notification rate cap.
//
// Logging / monitoring (docs/monitoring.md): structured
// logger.* only, never console.*, never secrets/tokens/chat
// ids/message text. Severity contract: logger.error = a
// user-visible failure or a trigger that will redeliver
// (alert policy fires on severity>=ERROR); logger.warn = a
// degraded-but-handled path (fallback taken, cap hit, dead
// token); logger.info = normal outcome counts. Keep new log
// lines inside that contract or the alert policy lies.

"use strict";

const {setGlobalOptions, logger} = require("firebase-functions/v2");
const {
  onDocumentCreated,
  onDocumentUpdated,
  onDocumentWritten,
} = require("firebase-functions/v2/firestore");
const {onRequest} = require("firebase-functions/v2/https");
const {defineSecret} = require("firebase-functions/params");
const admin = require("firebase-admin");
const logic = require("./lib/logic");
const reserve = require("./lib/reserve");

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
      // Re-audit2 H5: mirror the rules isAdmin() gate — an
      // unverified registration of the admin address (if
      // email/password were ever enabled) must not receive
      // admin alerts / order-chat snippets.
      if (user && user.uid && user.emailVerified === true) {
        uids.push(user.uid);
      }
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
    // ERROR severity: the trigger failed and will redeliver;
    // this is what the monitoring alert policy counts.
    logger.error("trigger handler failed, releasing claim for retry", {
      type: meta && meta.type,
      orderId: meta && meta.orderId,
      code: err && err.code,
    });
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
        signal: AbortSignal.timeout(5000),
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
async function validateNewOrder(orderId, order) {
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
  const verdict =
    logic.validateOrderEconomics({...order, id: orderId}, context);
  // Write-flood mitigation (final audit High): rules cannot
  // count, so flag buyers holding many open orders for admin
  // review (warning exempt from noti cap). App Check +
  // per-uid quota remain the full fix (SECURITY.md).
  if (typeof order.buyerId === "string" && order.buyerId) {
    try {
      const open = await db.collection("orders")
        .where("buyerId", "==", order.buyerId)
        .where("status", "in", [
          "pending_agent", "pending_payment", "paid",
          "confirmed", "agent_sent", "disputed",
        ])
        .limit(12)
        .select()
        .get();
      if (open.size > 10) {
        verdict.ok = false;
        verdict.issues.push("buyer_many_open_orders");
      }
    } catch (err) {
      logger.warn("open-order flood check failed", {
        code: err && err.code,
      });
    }
  }
  // The doc id is authoritative for the reservedOrderId
  // binding check, not any client-written id field.
  return verdict;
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
        // A fresh flag re-surfaces in the admin queue even if
        // an earlier flag on this order was acknowledged
        // (orderFlags.acknowledged, admin-only update in
        // rules; see backend-schema.md).
        acknowledged: false,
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
        const verdict = await validateNewOrder(orderId, order);
        if (!verdict.ok) {
          logger.warn("suspicious new order", {
            orderId,
            issues: verdict.issues,
          });
          await flagOrder(orderId, order, verdict.issues);
        }
        const overLimit = await overRateLimit("new_order", order.buyerId);
        // Re-audit C2 residual: the suspicious-order admin
        // warning is exempt from the rate cap — it must never
        // be the alert the cap eats. Over cap + suspicious =
        // admin warning only; over cap + clean = suppressed.
        const plan = logic.newOrderNotifyPlan({
          verdictOk: verdict.ok,
          overLimit,
        });
        if (!plan.sendOthers && !plan.sendAdminWarning) {
          logger.warn("new-order notifications rate limited", {orderId});
          return plan.status;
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
          if (plan.sendOthers && otherRecipients.length > 0) {
            await notify(otherRecipients, "new_order", orderId, order, {
              eventId: event.id,
            });
          }
          if (plan.sendAdminWarning && adminRecipients.length > 0) {
            await notify(adminRecipients, "new_order", orderId, order, {
              eventId: event.id,
              warning,
            });
          }
        }
        return plan.status;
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
        const admins = await adminUids();
        const recipients = logic.messageRecipients(
          order,
          admins,
          msg.senderId
        );
        // senderName is screened in logic.safeSenderName:
        // only an admin senderId may be labelled Admin Gary,
        // whatever the stored message claims (re-audit C4).
        await notify(recipients, "new_message", orderId, order, {
          senderName: msg.senderName,
          senderId: msg.senderId,
          adminUids: admins,
          text: msg.text,
          eventId: event.params.messageId,
        });
        return "completed";
      }
    );
  }
);

/// C2 + re-audit High 1/2 guard: account order completed ->
/// listing sold; cancelled/refunded -> listing back to
/// active; disputed (and every non-terminal status) flips
/// nothing — the reservation stays frozen while Gary
/// resolves the dispute, and his resolution choice is what
/// decides sold vs active (admin Close to completed is the
/// explicit sold choice). In a transaction, and ONLY when
/// logic.canSyncAccountListing passes (listing still
/// reserved, sellerId == order.agentId, reservedBy ==
/// buyerId AND reservedOrderId == this order, both present)
/// — a crafted/second order flips nothing and is flagged.
/// Legacy reservations without reservedOrderId never
/// auto-flip: blocked + flagged, Gary releases manually.
/// Never resurrects a sold listing.
async function syncAccountListing(orderId, order) {
  const toStatus = logic.accountListingSyncTarget(order);
  if (
    !toStatus ||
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
      if (!logic.canSyncAccountListing({...order, id: orderId}, listing)) {
        // Already in the target state with the reserve stamps
        // cleared (a redelivered event after a successful
        // sync, or Gary's manual release) is benign; anything
        // else — including a legacy reservation with no
        // reservedOrderId — is a blocked flip for manual
        // resolution, and is flagged below.
        return listing.status === toStatus &&
            listing.sellerId === order.agentId &&
            !listing.reservedBy &&
            !listing.reservedOrderId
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
        // Cooldown (H3/M1 + re-audit Medium 6): earlier ping
        // claims from the same sender on the same order,
        // server-timed (claimedAtMs) instead of the
        // client-written ping.createdAt, which a direct-API
        // user could forge to bypass the cooldown (audit H1).
        // ORDER BY createdAt DESC LIMIT 5: the decision is
        // always made from the LATEST earlier ping. The old
        // unordered limit(50) could return 50 old claims and
        // miss the recent one once history grew. This needs
        // the composite index notificationEvents(senderId ASC,
        // type ASC, orderId ASC, createdAt DESC) — console
        // step in SECURITY.md; until it is Enabled the query
        // fails FAILED_PRECONDITION and we fall back to the
        // old bounded unordered read (decision still sorted
        // by logic.pingCooldownDecision) rather than dropping
        // the cooldown entirely. Suppressed pings keep their
        // claim, so the window runs from the last attempt.
        try {
          const base = db
            .collection("notificationEvents")
            .where("senderId", "==", ping.senderId)
            .where("type", "==", "ping")
            .where("orderId", "==", ping.orderId)
            .select("claimedAtMs", "createdAt");
          let earlier;
          try {
            earlier = await base.orderBy("createdAt", "desc").limit(5).get();
          } catch (indexErr) {
            logger.warn(
              "ping cooldown ordered query failed (index?), " +
                "falling back to bounded unordered read",
              {code: indexErr && indexErr.code}
            );
            earlier = await base.limit(50).get();
          }
          const previousMs = [];
          earlier.forEach((doc) => {
            if (doc.id === String(event.id)) return;
            const ms = doc.get("claimedAtMs");
            if (Number.isFinite(ms)) previousMs.push(ms);
          });
          if (
            logic.pingCooldownDecision(previousMs, Date.now()) ===
            "cooldown"
          ) {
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


/// Support form -> Admin Team alert (FCM + Telegram, $0 within
/// existing quotas). Rate-capped per sender; message itself is
/// already stored and visible in Admin Panel even if capped.
exports.notifySupportMessage = onDocumentCreated(
  {document: "supportMessages/{messageId}", secrets: [telegramBotToken]},
  async (event) => {
    const msg = event.data && event.data.data();
    if (!msg || !msg.userId) return;
    await withClaim(
      event.id,
      {type: "support", senderId: msg.userId,
        orderId: event.params.messageId},
      async () => {
        if (await overRateLimit("support", msg.userId)) {
          logger.info("support notify suppressed by rate limit", {});
          return "suppressed_rate_limit";
        }
        const admins = await adminUids();
        if (admins.length === 0) return "completed";
        await notify(admins, "support", event.params.messageId, null, {
          eventId: event.params.messageId,
          category: msg.category,
          text: msg.message,
        });
        return "completed";
      }
    );
  }
);

/// Agent application -> Admin alert (FCM + Telegram).
/// Gary 2026-12-30: applications sat unseen in Admin Panel,
/// and the create-only trigger then missed re-files (pending
/// user re-applied, no alert). Now written-trigger: create,
/// rejected -> pending re-file, and pending overwrite with a
/// newer updatedAt all alert (logic.agentApplicationNotifyKind);
/// approve/reject/no-op writes do not. Applicant/status
/// re-checked here (rules already enforce both) so a
/// legacy/forged doc cannot alert Admin. Rate-capped per
/// applicant; the application stays visible in Admin Panel
/// even when capped.
exports.notifyAgentApplication = onDocumentWritten(
  {document: "agentApplications/{uid}", secrets: [telegramBotToken]},
  async (event) => {
    const before = event.data && event.data.before.exists
      ? event.data.before.data() : null;
    const app = event.data && event.data.after.exists
      ? event.data.after.data() : null;
    if (!app) return;
    const kind = logic.agentApplicationNotifyKind(before, app);
    if (!kind) return;
    const uid = event.params.uid;
    await withClaim(
      event.id,
      {type: "agent_application", senderId: uid, orderId: uid},
      async () => {
        if (app.applicantId !== uid || app.status !== "pending") {
          logger.warn("agent application notify suppressed: mismatch", {});
          return "suppressed_mismatch";
        }
        if (await overRateLimit("agent_application", uid)) {
          logger.info("agent application notify suppressed by rate limit", {});
          return "suppressed_rate_limit";
        }
        const admins = await adminUids();
        if (admins.length === 0) return "completed";
        await notify(admins, "agent_application", uid, null, {
          eventId: event.id,
          kind,
          name: app.name,
          senderId: uid,
          adminUids: admins,
          currencies: app.currencies,
        });
        return "completed";
      }
    );
  }
);

/// Boost Admin chat -> the other side (FCM + Telegram).
/// A user message alerts Admin; an Admin reply alerts the
/// thread owner. Sender/role consistency is re-checked here
/// (rules already enforce it) so a legacy/forged doc cannot
/// alert the wrong person. Rate-capped per sender; the
/// message itself stays visible in the chat/Admin Panel even
/// when capped.
exports.notifyBoostMessage = onDocumentCreated(
  {
    document: "boostChats/{userId}/messages/{messageId}",
    secrets: [telegramBotToken],
  },
  async (event) => {
    const msg = event.data && event.data.data();
    if (!msg || !msg.senderId) return;
    const threadUserId = event.params.userId;
    await withClaim(
      event.id,
      {type: "boost_message", senderId: msg.senderId,
        orderId: threadUserId},
      async () => {
        const threadSnap = await db
          .collection("boostChats")
          .doc(threadUserId)
          .get();
        if (!threadSnap.exists) return "completed";
        const admins = await adminUids();
        const senderIsAdmin = admins.includes(msg.senderId);
        const consistent = senderIsAdmin
          ? msg.senderRole === "admin"
          : msg.senderId === threadUserId &&
            msg.senderRole === "user";
        if (!consistent) {
          logger.warn("boost notify suppressed: sender mismatch", {});
          return "suppressed_sender_mismatch";
        }
        if (await overRateLimit("boost_message", msg.senderId)) {
          logger.info("boost notify suppressed by rate limit", {});
          return "suppressed_rate_limit";
        }
        const recipients = logic.boostRecipients(
          threadUserId,
          admins,
          msg.senderId
        );
        if (recipients.length === 0) return "completed";
        await notify(recipients, "boost_message", threadUserId, null, {
          senderName: msg.senderName,
          senderId: msg.senderId,
          adminUids: admins,
          text: msg.text,
          eventId: event.params.messageId,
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
    // Re-audit Medium 5: private chat only. Redeeming in a
    // group would send every order alert to the whole group.
    // A code sent in a group is rejected WITHOUT being
    // consumed (the same link works privately); non-code
    // group chatter is ignored silently.
    const chatDecision = logic.telegramChatDecision(
      message.chat && message.chat.type,
      Boolean(code)
    );
    if (chatDecision === "ignore") {
      res.status(200).send("ok");
      return;
    }
    if (chatDecision === "reject_group_code") {
      await reply(
        "TrustPay ချိတ်ဆက်မှုကို ဒီ bot နဲ့ private chat မှာပဲ " +
          "လုပ်ရပါမယ် — group ထဲမှာ ချိတ်လို့ မရပါ (အော်ဒါ " +
          "အကြောင်းကြားချက်တွေ group တစ်ခုလုံး မြင်ရနိုင်လို့ပါ)။ " +
          "App Profile က link ကို private chat မှာ ပြန်နှိပ်ပါ။ / " +
          "Link TrustPay in a private chat with this bot, not in " +
          "a group — order alerts would be visible to everyone " +
          "here. Tap the Connect Telegram link again and choose " +
          "the private chat. Your link code was not used."
      );
      res.status(200).send("ok");
      return;
    }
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
    // chats to one code). Re-audit Medium 5b: if the uid is
    // already linked to a DIFFERENT chat, the link is NOT
    // silently moved and the code is NOT consumed — the user
    // disconnects in Profile first, then links again.
    let outcome = null; // {uid} | {blocked: true} | null
    try {
      outcome = await db.runTransaction(async (tx) => {
        const snap = await tx.get(codeRef);
        const status = logic.linkCodeStatus(
          snap.exists ? snap.data() : null,
          Date.now()
        );
        if (status !== "ok") return null;
        const uid = snap.get("uid");
        const linkRef = db.collection("telegramLinks").doc(uid);
        const existing = await tx.get(linkRef);
        if (
          existing.exists &&
          logic.linkOverwriteDecision(existing.get("chatId"), chatId) ===
            "overwrite_blocked"
        ) {
          return {blocked: true};
        }
        tx.set(linkRef, {
          chatId,
          username,
          linkedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.update(codeRef, {
          used: true,
          usedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        return {uid};
      });
    } catch (err) {
      // Transient failure: 500 so Telegram retries the update
      // instead of the user losing the link silently.
      logger.error("telegram code redemption failed", {
        code: err && err.code,
      });
      res.status(500).send("error");
      return;
    }
    if (outcome && outcome.blocked) {
      await reply(
        "ဒီ TrustPay account က အခြား Telegram chat တစ်ခုနဲ့ " +
          "ချိတ်ထားပြီးသား ဖြစ်နေပါတယ်။ အသစ် ချိတ်ချင်ရင် " +
          "TrustPay Profile ထဲမှာ အရင် Disconnect လုပ်ပြီး " +
          "Connect Telegram ကို ပြန်နှိပ်ပါ။ / This TrustPay " +
          "account is already linked to a different Telegram " +
          "chat. To move alerts here, disconnect Telegram in " +
          "your TrustPay Profile first, then connect again. " +
          "Your link code was not used."
      );
      res.status(200).send("ok");
      return;
    }
    if (!outcome || !outcome.uid) {
      await reply(
        "ဒီ link က သက်တမ်းကုန်/သုံးပြီးသား ဖြစ်နေပါပြီ။ " +
          "TrustPay Profile ကနေ အသစ် ပြန်ချိတ်ပါ။ / This link " +
          "is expired or already used. Connect again from your " +
          "TrustPay Profile."
      );
      res.status(200).send("ok");
      return;
    }
    logger.info("telegram linked", {uid: outcome.uid});
    await reply(
      "TrustPay ချိတ်ဆက်ပြီးပါပြီ ✅ အော်ဒါ အကြောင်းကြားချက်တွေ " +
        "ဒီမှာ ရောက်လာပါမယ်။ / TrustPay connected ✅ Order " +
        "alerts will arrive here."
    );
    res.status(200).send("ok");
  }
);

/// Account reserve (re-audit C3 residual — bare reserve):
/// the ONLY way an account listing becomes reserved or an
/// account order is created. Rules deny both direct client
/// writes; this function (Admin SDK) does them atomically:
/// verify the Firebase ID token, build the order FROM the
/// listing server-side, stamp reservedBy/reservedAt/
/// reservedOrderId on the listing, create the order — one
/// transaction, so reserve-without-order and
/// order-without-reserve are both impossible.
///
/// Contract: POST JSON {listingId, requestId} with
/// Authorization: Bearer <Firebase ID token>.
/// 200 {orderId}; errors {error} with 400/401/403/404/409/
/// 429 (see lib/reserve.js). requestId is the client's
/// idempotency key: the order id is derived from
/// (uid, requestId), a retry returns the same orderId, and
/// reusing a requestId for a different listing is a 409.
/// Caps: max 5 open account orders per buyer, max 20 reserve
/// attempts per buyer per clock hour (reserveAttempts/{uid},
/// Admin-SDK-only collection, rules default-deny).
/// CORS: production PWA origin + localhost dev only.
exports.reserveAccountOrder = onRequest(async (req, res) => {
  const sendJson = (status, payload) => {
    res.status(status).json(payload);
  };
  res.set("Cache-Control", "no-store");
  res.set("Vary", "Origin");
  const origin = req.get("origin");
  const allowedOrigin = reserve.corsAllowedOrigin(origin);
  if (origin && !allowedOrigin) {
    sendJson(403, {error: "Origin not allowed."});
    return;
  }
  if (allowedOrigin) {
    res.set("Access-Control-Allow-Origin", allowedOrigin);
    res.set("Access-Control-Allow-Methods", "POST, OPTIONS");
    res.set("Access-Control-Allow-Headers", "Authorization, Content-Type");
    res.set("Access-Control-Max-Age", "3600");
  }
  if (req.method === "OPTIONS") {
    res.status(204).send("");
    return;
  }
  if (req.method !== "POST") {
    sendJson(405, {error: "POST required."});
    return;
  }
  const contentLength = Number(req.get("content-length") || 0);
  if (contentLength > 4096) {
    sendJson(400, {error: "Request too large."});
    return;
  }
  let body = req.body;
  if (typeof body === "string") {
    try {
      body = JSON.parse(body);
    } catch (_) {
      body = null;
    }
  }
  const validated = reserve.validateReserveRequest(body);
  if (!validated.ok) {
    sendJson(validated.status, {error: validated.error});
    return;
  }
  const authHeader = req.get("authorization") || "";
  const tokenMatch = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!tokenMatch) {
    sendJson(401, {error: "Sign in required."});
    return;
  }
  let decoded;
  try {
    decoded = await admin.auth().verifyIdToken(tokenMatch[1].trim(), true);
  } catch (err) {
    logger.warn("reserve token verification failed", {
      code: err && err.code,
    });
    sendJson(401, {error: "Sign in required."});
    return;
  }
  const buyerId = decoded.uid;
  if (!decoded.email || decoded.email_verified !== true) {
    sendJson(403, {error: "A verified email is required."});
    return;
  }
  const {listingId, requestId, expectedPriceMmk} = validated;
  const orderId = reserve.reserveOrderId(buyerId, requestId);
  const listingRef = db.collection("accountListings").doc(listingId);
  const orderRef = db.collection("orders").doc(orderId);
  const userRef = db.collection("users").doc(buyerId);
  const counterRef = db.collection("reserveAttempts").doc(buyerId);
  try {
    const outcome = await db.runTransaction(async (tx) => {
      const userSnap = await tx.get(userRef);
      if (!userSnap.exists) {
        return {status: 403, error: "Complete sign-up before ordering."};
      }
      const orderSnap = await tx.get(orderRef);
      const idem = reserve.idempotencyDecision(
        orderSnap.exists ? orderSnap.data() : null,
        {buyerId, listingId}
      );
      if (idem === "return_existing") return {orderId};
      if (idem === "conflict") {
        return {
          status: 409,
          error: "requestId was already used for a different order.",
        };
      }
      // ALL reads before ANY write (Firestore transaction
      // rule): counter, listing, and the buyer's OPEN
      // account orders for the cap. Re-audit2: query the
      // open statuses directly (equality + status-in merge
      // on single-field indexes, no composite index needed)
      // and stop at the cap — the old buyerId scan capped
      // at 500 let a buyer with >500 history orders bypass
      // the cap and cost 500 reads per attempt.
      const counterSnap = await tx.get(counterRef);
      const listingSnap = await tx.get(listingRef);
      const buyerOrders = await tx.get(
        db
          .collection("orders")
          .where("buyerId", "==", buyerId)
          .where("type", "==", "account")
          .where("status", "in", reserve.OPEN_ORDER_STATUSES)
          .select("type", "status")
          .limit(reserve.MAX_OPEN_ACCOUNT_ORDERS)
      );
      // Hourly attempt cap, counted transactionally. Failed
      // attempts below still commit this increment (the
      // callback returns an error outcome instead of
      // throwing), so probing/griefing burns the budget.
      const attempt = reserve.attemptDecision(
        counterSnap.exists ? counterSnap.data() : null,
        Date.now()
      );
      if (!attempt.allowed) {
        return {
          status: 429,
          error: "Too many reserve attempts. Try again later.",
        };
      }
      tx.set(counterRef, {
        hourBucket: attempt.hourBucket,
        count: attempt.nextCount,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        expiresAt: admin.firestore.Timestamp.fromMillis(
          Date.now() + 48 * 60 * 60 * 1000
        ),
      });
      const listing = listingSnap.exists ? listingSnap.data() : null;
      const listingCheck = reserve.validateListingForReserve(
        listing,
        buyerId,
        expectedPriceMmk
      );
      if (!listingCheck.ok) {
        return {status: listingCheck.status, error: listingCheck.error};
      }
      const openCount = reserve.countOpenAccountOrders(
        buyerOrders.docs.map((doc) => doc.data())
      );
      if (openCount >= reserve.MAX_OPEN_ACCOUNT_ORDERS) {
        return {
          status: 429,
          error:
            "You already have 5 open account orders. " +
            "Finish or cancel one first.",
        };
      }
      const now = admin.firestore.FieldValue.serverTimestamp();
      tx.set(
        orderRef,
        reserve.buildAccountOrder({
          orderId,
          listingId,
          listing,
          buyerId,
          now,
        })
      );
      tx.update(listingRef, {
        status: "reserved",
        reservedBy: buyerId,
        reservedAt: now,
        reservedOrderId: orderId,
        updatedAt: now,
      });
      return {orderId};
    });
    if (outcome.orderId) {
      logger.info("account reserved", {orderId: outcome.orderId, listingId});
      sendJson(200, {orderId: outcome.orderId});
    } else {
      sendJson(outcome.status || 400, {error: outcome.error || "Failed."});
    }
  } catch (err) {
    logger.error("reserveAccountOrder failed", {code: err && err.code});
    sendJson(500, {error: "Could not reserve. Please try again."});
  }
});
