// TrustPay account-reserve logic — pure helpers for the
// reserveAccountOrder HTTPS function (re-audit C3 residual:
// bare reserve). No Firebase imports: index.js does Auth
// verification + the Firestore transaction, everything
// decidable without I/O lives here and is unit-tested
// (functions/test/reserve.test.js).
//
// Contract (client agent implements against this):
//   POST {listingId, requestId, expectedPriceMmk}
//   Authorization: Bearer <Firebase ID token>
//   200 {orderId}            — reserved (or idempotent retry)
//   4xx {error: "<message>"} — 400 bad request, 401 no/invalid
//     token, 403 unverified email / no user doc / own listing,
//     404 listing not found, 409 listing not active / malformed
//     / requestId reused for a different listing,
//     429 open-order cap or hourly attempt cap.
// requestId is a client-generated idempotency key (UUID
// recommended, 16–128 chars of [A-Za-z0-9_-]). The order id is
// derived deterministically from (buyer uid, requestId), so a
// retry after a timeout returns the SAME orderId instead of
// reserving twice; reusing a requestId for a DIFFERENT listing
// is a 409. A fresh purchase attempt must use a fresh
// requestId — retrying a requestId whose order was cancelled
// returns that cancelled order's id, it does not re-reserve.

"use strict";

const crypto = require("node:crypto");

/// Caps (documented in SECURITY.md / backend-schema.md):
/// at most 5 OPEN account orders per buyer at once (a buyer
/// cannot lock up the whole account market), and at most 20
/// reserve attempts per buyer per clock hour (counted
/// transactionally in reserveAttempts/{uid}; idempotent
/// retries of an already-created order do not count).
const MAX_OPEN_ACCOUNT_ORDERS = 5;
const MAX_RESERVE_ATTEMPTS_PER_HOUR = 20;
/// Open = not terminal. Disputed counts as open (frozen).
const OPEN_ORDER_STATUSES = Object.freeze([
  "pending_agent",
  "pending_payment",
  "paid",
  "confirmed",
  "agent_sent",
  "disputed",
]);

const ALLOWED_ORIGINS = Object.freeze([
  "https://trustpaymm.vercel.app",
  "https://trustpay-ashen.vercel.app",
]);

/// CORS origin decision: the production PWA origin, plus
/// localhost / 127.0.0.1 on any port for local dev. Returns
/// the origin to echo in Access-Control-Allow-Origin, or null
/// (no CORS headers; index.js rejects browser requests from
/// other origins with 403). Requests with no Origin header
/// (non-browser) are not CORS-governed — the ID token is the
/// gate there.
function corsAllowedOrigin(origin) {
  if (typeof origin !== "string" || !origin) return null;
  if (ALLOWED_ORIGINS.includes(origin)) return origin;
  if (/^http:\/\/(localhost|127\.0\.0\.1)(:\d{1,5})?$/.test(origin)) {
    return origin;
  }
  return null;
}

/// Validate the JSON body. Returns {ok:true, listingId,
/// requestId, expectedPriceMmk} or {ok:false, status:400,
/// error}. expectedPriceMmk is the price the buyer saw
/// (re-audit2 TOCTOU pin): optional for old clients during
/// the deploy window, but when present it must be a sane
/// integer and validateListingForReserve 409s on mismatch,
/// so a seller price hike between view and tap cannot lock
/// the buyer into unseen terms. New clients always send it.
function validateReserveRequest(body) {
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return {ok: false, status: 400, error: "JSON body required."};
  }
  const {listingId, requestId, expectedPriceMmk} = body;
  if (
    typeof listingId !== "string" ||
    listingId.length === 0 ||
    listingId.length > 128 ||
    listingId !== listingId.trim() ||
    listingId.includes("/") ||
    listingId === "." ||
    listingId === ".." ||
    /[\u0000-\u001f\u007f]/.test(listingId)
  ) {
    return {ok: false, status: 400, error: "Invalid listingId."};
  }
  if (
    typeof requestId !== "string" ||
    !/^[A-Za-z0-9_-]{16,128}$/.test(requestId)
  ) {
    return {
      ok: false,
      status: 400,
      error: "Invalid requestId (16-128 chars, A-Z a-z 0-9 _ -).",
    };
  }
  if (
    expectedPriceMmk !== undefined &&
    (!Number.isInteger(expectedPriceMmk) ||
      expectedPriceMmk <= 0 ||
      expectedPriceMmk > 1000000000000)
  ) {
    return {ok: false, status: 400, error: "Invalid expectedPriceMmk."};
  }
  return {
    ok: true, listingId, requestId,
    ...(expectedPriceMmk !== undefined ? {expectedPriceMmk} : {}),
  };
}

/// Deterministic order id for (buyer, requestId). The uid is
/// inside the hash so two buyers picking the same requestId
/// never collide, and the id reveals neither uid nor requestId.
function reserveOrderId(buyerId, requestId) {
  const hash = crypto
    .createHash("sha256")
    .update(`${buyerId}:${requestId}`)
    .digest("hex");
  return `acc_${hash.slice(0, 40)}`;
}

/// Idempotency verdict when an order already exists at the
/// deterministic id: same buyer + same listing + account type
/// is a retry (return it); anything else is requestId reuse
/// against a different purchase (409). A doc at that id that
/// is not this buyer's account order at all is also a
/// conflict — never hand back somebody else's order id.
function idempotencyDecision(existingOrder, {buyerId, listingId}) {
  if (!existingOrder) return "create";
  if (
    existingOrder.type === "account" &&
    existingOrder.buyerId === buyerId &&
    existingOrder.listingId === listingId
  ) {
    return "return_existing";
  }
  return "conflict";
}

/// Listing orderability, decided from the listing doc read
/// inside the transaction. Returns {ok:true} or
/// {ok:false, status, error}. The order is built FROM the
/// listing (never from client-supplied price/title), so a
/// malformed listing must fail closed here.
function validateListingForReserve(listing, buyerId, expectedPriceMmk) {
  if (!listing) {
    return {ok: false, status: 404, error: "Listing not found."};
  }
  if (listing.status !== "active") {
    return {
      ok: false,
      status: 409,
      error: "This account is no longer available.",
    };
  }
  if (typeof listing.sellerId !== "string" || !listing.sellerId) {
    return {ok: false, status: 409, error: "Listing is not orderable."};
  }
  if (listing.sellerId === buyerId) {
    return {
      ok: false,
      status: 403,
      error: "You cannot order your own listing.",
    };
  }
  if (
    !Number.isInteger(listing.priceMmk) ||
    listing.priceMmk <= 0 ||
    listing.priceMmk > 1000000000000 ||
    typeof listing.sellerName !== "string" ||
    !listing.sellerName.trim() ||
    listing.sellerName.length > 80 ||
    typeof listing.title !== "string" ||
    !listing.title.trim() ||
    listing.title.length > 120 ||
    !["game", "monetized"].includes(listing.category) ||
    typeof listing.platform !== "string" ||
    !listing.platform.trim() ||
    listing.platform.length > 60
  ) {
    return {ok: false, status: 409, error: "Listing is not orderable."};
  }
  if (
    expectedPriceMmk !== undefined &&
    listing.priceMmk !== expectedPriceMmk
  ) {
    return {
      ok: false,
      status: 409,
      error: "Price changed. Please review the listing again.",
    };
  }
  return {ok: true};
}

/// Build the order document server-side from the listing.
/// Economics (unchanged): exchange = priceMmk, fee = 1%
/// rounded, total = exchange + fee. Seller sits in the
/// agentId slot, exactly as the client-built orders did, so
/// chat/status/notification code is unchanged. Timestamps are
/// passed in (index.js supplies serverTimestamp sentinels) so
/// this stays pure.
function buildAccountOrder({orderId, listingId, listing, buyerId, now}) {
  const priceMmk = listing.priceMmk;
  const feeMmk = Math.round(priceMmk * 0.01);
  return {
    id: orderId,
    listingId,
    buyerId,
    agentId: listing.sellerId,
    agentName: listing.sellerName,
    agentVerified: listing.sellerVerified === true,
    currency: "MMK",
    direction: "buy",
    price: priceMmk,
    amount: priceMmk,
    exchangeMmk: priceMmk,
    feeMmk,
    totalMmk: priceMmk + feeMmk,
    status: "pending_agent",
    type: "account",
    title: listing.title,
    category: listing.category,
    platform: listing.platform,
    createdAt: now,
    updatedAt: now,
  };
}

/// Count a buyer's open account orders from a list of their
/// order docs. index.js now queries open account orders
/// DIRECTLY (buyerId + type + status-in, limit = cap), so
/// order history size cannot bypass the cap (re-audit2);
/// this counter remains as a pure check on what came back.
function countOpenAccountOrders(orders) {
  let count = 0;
  for (const o of orders || []) {
    if (
      o &&
      o.type === "account" &&
      OPEN_ORDER_STATUSES.includes(o.status)
    ) {
      count++;
    }
  }
  return count;
}

/// Hourly attempt counter decision. `counter` is the stored
/// reserveAttempts/{uid} data (or null); the window is the
/// clock hour (hourBucket = floor(nowMs / 3600000), same as
/// the notification caps). Returns {allowed, nextCount} —
/// index.js writes nextCount transactionally only when the
/// attempt proceeds; a rejected attempt does not increment
/// past the cap.
function attemptDecision(counter, nowMs) {
  const bucket = Math.floor(nowMs / (60 * 60 * 1000));
  const current =
    counter && counter.hourBucket === bucket &&
      Number.isInteger(counter.count) && counter.count > 0
      ? counter.count
      : 0;
  if (current >= MAX_RESERVE_ATTEMPTS_PER_HOUR) {
    return {allowed: false, hourBucket: bucket, nextCount: current};
  }
  return {allowed: true, hourBucket: bucket, nextCount: current + 1};
}

module.exports = {
  MAX_OPEN_ACCOUNT_ORDERS,
  MAX_RESERVE_ATTEMPTS_PER_HOUR,
  OPEN_ORDER_STATUSES,
  ALLOWED_ORIGINS,
  corsAllowedOrigin,
  validateReserveRequest,
  reserveOrderId,
  idempotencyDecision,
  validateListingForReserve,
  buildAccountOrder,
  countOpenAccountOrders,
  attemptDecision,
};
