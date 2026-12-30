"use strict";

// Pure-logic tests for reserveAccountOrder (lib/reserve.js).
// The Firestore transaction + ID-token verification in
// index.js need the emulator / a deployed function and are
// NOT covered here — see SECURITY.md deploy checklist.

const test = require("node:test");
const assert = require("node:assert/strict");
const reserve = require("../lib/reserve");

const listing = {
  sellerId: "seller1",
  sellerName: "Seller Su",
  category: "game",
  platform: "MLBB",
  title: "Mythic account",
  priceMmk: 100000,
  status: "active",
};

test("request validation: listingId + requestId shape", () => {
  assert.deepEqual(
    reserve.validateReserveRequest({
      listingId: "acc1",
      requestId: "123e4567-e89b-12d3-a456-426614174000",
    }),
    {
      ok: true,
      listingId: "acc1",
      requestId: "123e4567-e89b-12d3-a456-426614174000",
    }
  );
  for (const body of [
    null, undefined, "x", [], {},
    {listingId: "acc1"}, // no requestId
    {requestId: "a".repeat(16)}, // no listingId
    {listingId: "", requestId: "a".repeat(16)},
    {listingId: "a/b", requestId: "a".repeat(16)},
    {listingId: "..", requestId: "a".repeat(16)},
    {listingId: " acc1", requestId: "a".repeat(16)},
    {listingId: "x".repeat(129), requestId: "a".repeat(16)},
    {listingId: "acc1", requestId: "short"},
    {listingId: "acc1", requestId: "has spaces in it......"},
    {listingId: "acc1", requestId: "a".repeat(129)},
    {listingId: 42, requestId: "a".repeat(16)},
  ]) {
    const v = reserve.validateReserveRequest(body);
    assert.equal(v.ok, false, JSON.stringify(body));
    assert.equal(v.status, 400);
    assert.equal(typeof v.error, "string");
  }
});

test("idempotency: deterministic order id per buyer+requestId", () => {
  const a = reserve.reserveOrderId("buyer1", "req-1234567890abcd");
  assert.equal(a, reserve.reserveOrderId("buyer1", "req-1234567890abcd"));
  assert.match(a, /^acc_[0-9a-f]{40}$/);
  // Different buyer or different requestId: different order.
  assert.notEqual(a, reserve.reserveOrderId("buyer2", "req-1234567890abcd"));
  assert.notEqual(a, reserve.reserveOrderId("buyer1", "req-1234567890abce"));
  // Id reveals neither uid nor requestId.
  assert.ok(!a.includes("buyer1") && !a.includes("req-"));
});

test("idempotency decision: retry returns, reuse conflicts", () => {
  const existing = {
    type: "account", buyerId: "buyer1", listingId: "acc1",
    status: "pending_agent",
  };
  assert.equal(
    reserve.idempotencyDecision(null, {buyerId: "buyer1", listingId: "acc1"}),
    "create"
  );
  assert.equal(
    reserve.idempotencyDecision(existing, {buyerId: "buyer1", listingId: "acc1"}),
    "return_existing"
  );
  // Retry after cancellation still returns that order (client
  // must mint a fresh requestId for a fresh attempt).
  assert.equal(
    reserve.idempotencyDecision(
      {...existing, status: "cancelled"},
      {buyerId: "buyer1", listingId: "acc1"}
    ),
    "return_existing"
  );
  // Same requestId, different listing: conflict.
  assert.equal(
    reserve.idempotencyDecision(existing, {buyerId: "buyer1", listingId: "acc2"}),
    "conflict"
  );
  // A doc that is not this buyer's account order: conflict,
  // never hand back somebody else's order.
  assert.equal(
    reserve.idempotencyDecision(
      {...existing, buyerId: "other"}, {buyerId: "buyer1", listingId: "acc1"}),
    "conflict"
  );
  assert.equal(
    reserve.idempotencyDecision(
      {...existing, type: "money"}, {buyerId: "buyer1", listingId: "acc1"}),
    "conflict"
  );
});

test("listing orderability: active, not own, well-formed", () => {
  assert.deepEqual(reserve.validateListingForReserve(listing, "buyer1"),
    {ok: true});
  assert.equal(reserve.validateListingForReserve(null, "buyer1").status, 404);
  for (const status of ["reserved", "sold", undefined]) {
    const v = reserve.validateListingForReserve({...listing, status}, "buyer1");
    assert.equal(v.ok, false, String(status));
    assert.equal(v.status, 409);
  }
  const own = reserve.validateListingForReserve(listing, "seller1");
  assert.equal(own.ok, false);
  assert.equal(own.status, 403);
  for (const bad of [
    {...listing, priceMmk: 0},
    {...listing, priceMmk: -5},
    {...listing, priceMmk: 100.5},
    {...listing, priceMmk: "100000"},
    {...listing, sellerId: ""},
    {...listing, sellerName: ""},
    {...listing, title: ""},
    {...listing, title: "x".repeat(121)},
    {...listing, category: "other"},
    {...listing, platform: ""},
  ]) {
    const v = reserve.validateListingForReserve(bad, "buyer1");
    assert.equal(v.ok, false, JSON.stringify(bad));
    assert.equal(v.status, 409);
  }
});

test("order built server-side from listing, 1% fee economics", () => {
  const order = reserve.buildAccountOrder({
    orderId: "acc_abc",
    listingId: "acc1",
    listing,
    buyerId: "buyer1",
    now: "SERVER_TS",
  });
  assert.deepEqual(order, {
    id: "acc_abc",
    listingId: "acc1",
    buyerId: "buyer1",
    agentId: "seller1", // seller in the agentId slot
    agentName: "Seller Su",
    agentVerified: false,
    currency: "MMK",
    direction: "buy",
    price: 100000,
    amount: 100000,
    exchangeMmk: 100000,
    feeMmk: 1000,
    totalMmk: 101000,
    status: "pending_agent",
    type: "account",
    title: "Mythic account",
    category: "game",
    platform: "MLBB",
    createdAt: "SERVER_TS",
    updatedAt: "SERVER_TS",
  });
  // Fee rounding matches the client (round(price * 0.01)).
  const odd = reserve.buildAccountOrder({
    orderId: "x", listingId: "y", buyerId: "b", now: null,
    listing: {...listing, priceMmk: 99950},
  });
  assert.equal(odd.feeMmk, 1000); // 999.5 rounds up
  assert.equal(odd.totalMmk, 100950);
});

test("open-order cap counting", () => {
  const orders = [
    {type: "account", status: "pending_agent"},
    {type: "account", status: "paid"},
    {type: "account", status: "disputed"}, // frozen = open
    {type: "account", status: "completed"},
    {type: "account", status: "cancelled"},
    {type: "account", status: "refunded"},
    {type: "money", status: "paid"}, // money orders don't count
    null, {},
  ];
  assert.equal(reserve.countOpenAccountOrders(orders), 3);
  assert.equal(reserve.countOpenAccountOrders([]), 0);
  assert.equal(reserve.MAX_OPEN_ACCOUNT_ORDERS, 5);
});

test("hourly attempt cap decision", () => {
  const hourMs = 60 * 60 * 1000;
  const now = 100 * hourMs + 1234;
  assert.deepEqual(reserve.attemptDecision(null, now),
    {allowed: true, hourBucket: 100, nextCount: 1});
  assert.deepEqual(
    reserve.attemptDecision({hourBucket: 100, count: 19}, now),
    {allowed: true, hourBucket: 100, nextCount: 20});
  assert.deepEqual(
    reserve.attemptDecision({hourBucket: 100, count: 20}, now),
    {allowed: false, hourBucket: 100, nextCount: 20});
  // New clock hour resets; stale/garbage counters reset too.
  assert.deepEqual(
    reserve.attemptDecision({hourBucket: 99, count: 20}, now),
    {allowed: true, hourBucket: 100, nextCount: 1});
  assert.deepEqual(
    reserve.attemptDecision({hourBucket: 100, count: "x"}, now),
    {allowed: true, hourBucket: 100, nextCount: 1});
  assert.equal(reserve.MAX_RESERVE_ATTEMPTS_PER_HOUR, 20);
});

test("CORS: production origin + localhost dev only", () => {
  assert.equal(
    reserve.corsAllowedOrigin("https://trustpaymm.vercel.app"),
    "https://trustpaymm.vercel.app"
  );
  assert.equal(
    reserve.corsAllowedOrigin("https://trustpay-ashen.vercel.app"),
    "https://trustpay-ashen.vercel.app"
  );
  assert.equal(
    reserve.corsAllowedOrigin("http://localhost:5000"),
    "http://localhost:5000"
  );
  assert.equal(
    reserve.corsAllowedOrigin("http://127.0.0.1:8080"),
    "http://127.0.0.1:8080"
  );
  for (const origin of [
    "https://evil.example.com",
    "https://trustpay-ashen.vercel.app.evil.com",
    "http://trustpay-ashen.vercel.app", // http downgrade
    "https://localhost:5000",
    "http://localhost.evil.com",
    "", null, undefined, 42,
  ]) {
    assert.equal(reserve.corsAllowedOrigin(origin), null, String(origin));
  }
});

test("re-audit2 price pin: expectedPriceMmk validation + mismatch 409", () => {
  const ok = reserve.validateReserveRequest({
    listingId: "acc1", requestId: "a".repeat(16),
    expectedPriceMmk: 100000,
  });
  assert.equal(ok.ok, true);
  assert.equal(ok.expectedPriceMmk, 100000);
  // Absent = old client during deploy window, still allowed.
  assert.equal(reserve.validateReserveRequest({
    listingId: "acc1", requestId: "a".repeat(16),
  }).ok, true);
  for (const bad of [0, -1, 1.5, "100000", 1000000000001, null]) {
    const v = reserve.validateReserveRequest({
      listingId: "acc1", requestId: "a".repeat(16),
      expectedPriceMmk: bad,
    });
    assert.equal(v.ok, false, String(bad));
    assert.equal(v.status, 400);
  }
  // Matching price reserves; seller hike since view -> 409.
  assert.deepEqual(
    reserve.validateListingForReserve(listing, "buyer1", 100000),
    {ok: true});
  const hiked = reserve.validateListingForReserve(
    {...listing, priceMmk: 150000}, "buyer1", 100000);
  assert.equal(hiked.ok, false);
  assert.equal(hiked.status, 409);
  assert.match(hiked.error, /Price changed/);
});
