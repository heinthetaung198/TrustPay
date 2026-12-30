"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const logic = require("../lib/logic");

const order = {
  buyerId: "buyer1",
  agentId: "agent1",
  currency: "THB",
  direction: "buy",
  amount: 650,
};
const admins = ["admin1"];

test("new order notifies agent + admin, never buyer", () => {
  assert.deepEqual(logic.newOrderRecipients(order, admins), [
    "agent1",
    "admin1",
  ]);
  // Admin placing an order does not notify himself.
  assert.deepEqual(
    logic.newOrderRecipients({...order, buyerId: "admin1"}, admins),
    ["agent1"]
  );
});

test("agent-confirm: confirm/reject notify buyer + admin", () => {
  assert.deepEqual(
    logic.statusRecipients(order, admins, "pending_agent", "pending_payment"),
    ["buyer1", "admin1"]
  );
  assert.deepEqual(
    logic.statusRecipients(order, admins, "pending_agent", "cancelled"),
    ["buyer1", "admin1"]
  );
  // Other cancels still notify buyer + agent.
  assert.deepEqual(
    logic.statusRecipients(order, admins, "pending_payment", "cancelled"),
    ["buyer1", "agent1"]
  );
  const confirmed = logic.notificationFor("status", order, {
    from: "pending_agent",
    to: "pending_payment",
  });
  assert.match(confirmed.title, /Price confirmed/);
  const rejected = logic.notificationFor("status", order, {
    from: "pending_agent",
    to: "cancelled",
  });
  assert.match(rejected.title, /Order rejected/);
  const fresh = logic.notificationFor("new_order", order);
  assert.match(fresh.body, /confirm the price/);
});

test("chat message notifies other participants only", () => {
  assert.deepEqual(logic.messageRecipients(order, admins, "buyer1"), [
    "agent1",
    "admin1",
  ]);
  assert.deepEqual(logic.messageRecipients(order, admins, "agent1"), [
    "buyer1",
    "admin1",
  ]);
  assert.deepEqual(logic.messageRecipients(order, admins, "admin1"), [
    "buyer1",
    "agent1",
  ]);
});

test("status recipients follow the transition, incl admin Close", () => {
  assert.deepEqual(
    logic.statusRecipients(order, admins, "pending_payment", "paid"),
    ["agent1", "admin1"]
  );
  assert.deepEqual(
    logic.statusRecipients(order, admins, "paid", "confirmed"),
    ["buyer1", "agent1"]
  );
  assert.deepEqual(
    logic.statusRecipients(order, admins, "confirmed", "agent_sent"),
    ["buyer1", "admin1"]
  );
  // Admin Close -> buyer + agent; buyer Received (from
  // agent_sent) -> agent + admin (step buttons).
  for (const from of ["pending_payment", "paid", "confirmed"]) {
    assert.deepEqual(
      logic.statusRecipients(order, admins, from, "completed"),
      ["buyer1", "agent1"],
      from
    );
  }
  assert.deepEqual(
    logic.statusRecipients(order, admins, "agent_sent", "completed"),
    ["agent1", "admin1"]
  );
  assert.deepEqual(
    logic.statusRecipients(order, admins, "paid", "disputed"),
    ["buyer1", "agent1", "admin1"]
  );
  assert.deepEqual(
    logic.statusRecipients(order, admins, "paid", "paid"),
    []
  );
});

test("duplicate and blank uids are removed", () => {
  assert.deepEqual(logic.uniqUids(["a", "a", "", null, " b "]), ["a", "b"]);
  assert.deepEqual(
    logic.newOrderRecipients(order, ["agent1", "admin1", "admin1"]),
    ["agent1", "admin1"]
  );
});

test("notification text is bilingual and carries the summary", () => {
  const note = logic.notificationFor("new_order", order);
  assert.match(note.title, /New order/);
  assert.match(note.body, /THB Buy 650/);
  const closed = logic.notificationFor("status", order, {to: "completed"});
  assert.match(closed.title, /Order completed/);
  const msg = logic.notificationFor("new_message", order, {
    senderName: "Gary",
    text: "x".repeat(200),
  });
  assert.ok(msg.body.length < 100, "snippet is truncated");
});

test("deep link matches existing client handling", () => {
  assert.equal(logic.deepLink("abc123"), "/#/escrow?orderId=abc123");
  assert.equal(logic.deepLink(""), "/#/escrow");
});

test("only long real tokens are deliverable; dead-token codes prune", () => {
  assert.equal(logic.isDeliverableToken("x".repeat(22)), false);
  assert.equal(logic.isDeliverableToken("x".repeat(150)), true);
  assert.equal(logic.isDeliverableToken(null), false);
  assert.equal(
    logic.shouldPrune("messaging/registration-token-not-registered"),
    true
  );
  assert.equal(logic.shouldPrune("messaging/internal-error"), false);
});

test("message is data-only: SW displays, headers only in webpush", () => {
  const msg = logic.messageFor("new_message", "order42", order, {text: "hi"});
  // No auto-display payload anywhere: the service worker's
  // showNotification is the single display path (2026-12-16
  // real notifications logged FCM success but showed nothing
  // when relying on SDK auto-display).
  assert.equal("notification" in msg, false);
  assert.equal("notification" in msg.webpush, false);
  assert.equal("fcmOptions" in msg.webpush, false);
  assert.deepEqual(msg.webpush, {
    headers: {Urgency: "high", TTL: "86400"},
  });
  // Title/body/url/tag travel in data, every value a string.
  assert.match(msg.data.title, /New message/);
  assert.match(msg.data.body, /hi/);
  assert.equal(msg.data.url, "/#/escrow?orderId=order42");
  assert.equal(msg.data.orderId, "order42");
  assert.equal(msg.data.type, "new_message");
  assert.equal(msg.data.tag, "trustpay-new_message-order42");
  // Unique tag per message/event so same-tag replacement is
  // never silently swallowed.
  const msg2 = logic.messageFor("new_message", "order42", order, {
    text: "hi",
    eventId: "msg99",
  });
  assert.equal(msg2.data.tag, "trustpay-new_message-order42-msg99");
  assert.notEqual(msg2.data.tag, msg.data.tag);
  for (const v of Object.values(msg.data)) {
    assert.equal(typeof v, "string");
  }
  // Tag is per order+type, sanitised, with a safe fallback.
  assert.equal(
    logic.notificationTag("status", "a/b c"),
    "trustpay-status-abc"
  );
  assert.equal(logic.notificationTag("", ""), "trustpay-update");
});

test("telegram start code parsing", () => {
  assert.equal(logic.parseStartCode("/start AbC123_-xYz9"), "AbC123_-xYz9");
  assert.equal(
    logic.parseStartCode("/start@trustpay_noti_bot AbC123_-xYz9"),
    "AbC123_-xYz9"
  );
  assert.equal(logic.parseStartCode("/start"), null);
  assert.equal(logic.parseStartCode("hello"), null);
  assert.equal(logic.parseStartCode(null), null);
});

test("telegram link code expiry / used / missing", () => {
  const now = 1_000_000;
  assert.equal(
    logic.linkCodeStatus({uid: "u1", used: false, expiresAt: now + 1000}, now),
    "ok"
  );
  assert.equal(
    logic.linkCodeStatus({uid: "u1", used: false, expiresAt: now - 1}, now),
    "expired"
  );
  assert.equal(
    logic.linkCodeStatus({uid: "u1", used: true, expiresAt: now + 1000}, now),
    "used"
  );
  assert.equal(logic.linkCodeStatus(null, now), "missing");
  assert.equal(
    logic.linkCodeStatus(
      {uid: "u1", used: false, expiresAt: {toMillis: () => now + 5}},
      now
    ),
    "ok"
  );
  // H1: expiry derives from server createdAt + 15m; a forged
  // far-future expiresAt cannot extend an old code, and a
  // skewed client expiresAt cannot kill a fresh one.
  assert.equal(
    logic.linkCodeStatus(
      {uid: "u1", used: false, createdAt: now - logic.LINK_CODE_TTL_MS - 1,
       expiresAt: now + 10 * 365 * 24 * 3600 * 1000},
      now
    ),
    "expired"
  );
  assert.equal(
    logic.linkCodeStatus(
      {uid: "u1", used: false,
       createdAt: {toMillis: () => now - 1000}, expiresAt: now - 1},
      now
    ),
    "ok"
  );
});

test("telegram targets map linked recipients only", () => {
  assert.deepEqual(
    logic.telegramTargets(["buyer1", "agent1", "admin1", "agent1"], {
      agent1: 12345,
      admin1: "67890",
    }),
    [
      {uid: "agent1", chatId: 12345},
      {uid: "admin1", chatId: 67890},
    ]
  );
  assert.deepEqual(logic.telegramTargets(["buyer1"], {}), []);
});

test("telegram message format + escrow button, same snippet", () => {
  const msg = logic.telegramMessageFor("new_message", "order42", order, {
    senderName: "Gary",
    text: "x".repeat(200),
  });
  assert.match(msg.text, /New message/);
  assert.ok(msg.text.length < 160, "snippet truncated like FCM");
  const button = msg.reply_markup.inline_keyboard[0][0];
  assert.equal(
    button.url,
    "https://trustpaymm.vercel.app/#/escrow?orderId=order42"
  );
  const closed = logic.telegramMessageFor("status", "order42", order, {
    to: "completed",
  });
  assert.match(closed.text, /Order completed/);
});

test("telegram blocked/dead chat removes link, others keep it", () => {
  assert.equal(
    logic.shouldRemoveTelegramLink(403, "Forbidden: bot was blocked"),
    true
  );
  assert.equal(logic.shouldRemoveTelegramLink(400, "Bad Request: chat not found"), true);
  assert.equal(logic.shouldRemoveTelegramLink(400, "message is too long"), false);
  assert.equal(logic.shouldRemoveTelegramLink(500, "Internal"), false);
});

test("dedupeTokenEntries: devices + legacy, deduped, FIDs dropped", () => {
  const long = "x".repeat(140);
  const other = "y".repeat(140);
  const out = logic.dedupeTokenEntries([
    {uid: "u1", token: long, deviceId: "phone"},
    {uid: "u1", token: long}, // legacy duplicate
    {uid: "u1", token: other, deviceId: "laptop"},
    {uid: "u2", token: "z".repeat(22)}, // old FID
    {uid: "u2", token: null},
    null,
  ]);
  assert.equal(out.length, 2);
  assert.equal(out[0].deviceId, "phone");
  assert.equal(out[1].deviceId, "laptop");
});

test("account order summary shows title + MMK total", () => {
  const accountOrder = {
    buyerId: "buyer1",
    agentId: "seller1",
    type: "account",
    title: "Mythic account, 120 skins",
    category: "game",
    platform: "Mobile Legends",
    currency: "MMK",
    direction: "buy",
    amount: 150000,
    totalMmk: 151500,
  };
  assert.equal(
    logic.orderSummary(accountOrder),
    "Mythic account, 120 skins · 151,500 MMK"
  );
  const note = logic.notificationFor("new_order", accountOrder);
  assert.match(note.body, /Mythic account/);
  assert.match(note.body, /151,500 MMK/);
  // Recipients unchanged: seller (agent slot) + admin, never buyer.
  assert.deepEqual(
    logic.newOrderRecipients(accountOrder, ["admin1"]),
    ["seller1", "admin1"]
  );
});

test("ping notifies other participants, never sender", () => {
  assert.deepEqual(logic.pingRecipients(order, admins, "buyer1"), [
    "agent1",
    "admin1",
  ]);
  assert.deepEqual(logic.pingRecipients(order, admins, "agent1"), [
    "buyer1",
    "admin1",
  ]);
  const note = logic.notificationFor("ping", order);
  assert.match(note.title, /Please check the order chat/);
  const tg = logic.telegramMessageFor("ping", "ord1", order);
  assert.match(tg.text, /Please check the order chat/);
});

test("ping cooldown is 5 minutes per sender", () => {
  const now = 1_000_000_000;
  assert.equal(logic.pingOnCooldown([now - 60_000], now), true);
  assert.equal(
    logic.pingOnCooldown([now - logic.PING_COOLDOWN_MS], now),
    false
  );
  assert.equal(logic.pingOnCooldown([], now), false);
  assert.equal(logic.pingOnCooldown([NaN, null], now), false);
});

test("window expiry cancel notifies everyone with expiry text", () => {
  // Expiry from expirable statuses — all three hear about it.
  for (const from of ["pending_agent", "pending_payment"]) {
    assert.deepEqual(
      logic.statusRecipients(
        order, admins, from, "cancelled", "expired"),
      ["buyer1", "agent1", "admin1"]
    );
  }
  const note = logic.notificationFor("status", order, {
    from: "paid",
    to: "cancelled",
    cancelReason: "expired",
  });
  assert.match(note.title, /not completed within 30 minutes/);
  const accountNote = logic.notificationFor(
    "status",
    {...order, type: "account", title: "MLBB"},
    {from: "confirmed", to: "cancelled", cancelReason: "expired"}
  );
  assert.match(accountNote.title, /not completed within 2 hours/);
  // Plain reject text unchanged.
  const rejected = logic.notificationFor("status", order, {
    from: "pending_agent",
    to: "cancelled",
  });
  assert.match(rejected.title, /Order rejected/);
});

// ---------- Security fixes (audit 2026-12-19, area B) ----------

test("H5: admin is email-only allowlist", () => {
  assert.deepEqual([...logic.ADMIN_EMAILS], ["arn0ld190487@gmail.com"]);
  assert.equal(logic.isAdminEmail("arn0ld190487@gmail.com"), true);
  assert.equal(logic.isAdminEmail(" ARN0LD190487@gmail.com "), true);
  assert.equal(logic.isAdminEmail("agent@example.com"), false);
  assert.equal(logic.isAdminEmail(null), false);
  assert.equal(logic.isAdminEmail(""), false);
});

test("H2: constant-time secret compare", () => {
  assert.equal(logic.constantTimeEqual("s3cret-token", "s3cret-token"), true);
  assert.equal(logic.constantTimeEqual("s3cret-token", "s3cret-tokem"), false);
  assert.equal(logic.constantTimeEqual("short", "a-much-longer-secret"), false);
  assert.equal(logic.constantTimeEqual("", "x"), false);
  assert.equal(logic.constantTimeEqual(null, "x"), false);
  assert.equal(logic.constantTimeEqual("x", undefined), false);
});

test("re-audit: account listing sync needs exact reservedOrderId binding", () => {
  const acctOrder = {
    id: "ord1",
    buyerId: "buyer1",
    agentId: "seller1",
    type: "account",
    listingId: "lst1",
    status: "completed",
  };
  const reserved = {
    sellerId: "seller1",
    status: "reserved",
    reservedBy: "buyer1",
    reservedOrderId: "ord1",
  };
  assert.equal(logic.canSyncAccountListing(acctOrder, reserved), true);
  // Someone else's reserved listing: crafted order flips nothing.
  assert.equal(
    logic.canSyncAccountListing(acctOrder, {...reserved, sellerId: "victim"}),
    false
  );
  // Not reserved: never resurrect sold / re-sell active.
  assert.equal(
    logic.canSyncAccountListing(acctOrder, {...reserved, status: "sold"}),
    false
  );
  assert.equal(
    logic.canSyncAccountListing(acctOrder, {...reserved, status: "active"}),
    false
  );
  // Same buyer, SECOND order: reservedOrderId binds to ord1 only.
  assert.equal(
    logic.canSyncAccountListing({...acctOrder, id: "ord2"}, reserved),
    false
  );
  assert.equal(
    logic.canSyncAccountListing(acctOrder, {...reserved, reservedBy: "other"}),
    false
  );
  // Legacy reservation without reservedOrderId: NEVER auto-flip
  // (admin releases manually), even for the right buyer/seller.
  const legacy = {sellerId: "seller1", status: "reserved", reservedBy: "buyer1"};
  assert.equal(logic.canSyncAccountListing(acctOrder, legacy), false);
  assert.equal(
    logic.canSyncAccountListing(acctOrder, {...legacy, reservedOrderId: ""}),
    false
  );
  assert.equal(
    logic.canSyncAccountListing(acctOrder, {sellerId: "seller1", status: "reserved"}),
    false
  );
  assert.equal(logic.canSyncAccountListing(acctOrder, null), false);
  assert.equal(logic.canSyncAccountListing(null, reserved), false);
});

test("re-audit: listing sync target — completed sold, cancel/refund active, disputed frozen", () => {
  const base = {type: "account", listingId: "lst1"};
  assert.equal(logic.accountListingSyncTarget({...base, status: "completed"}), "sold");
  assert.equal(logic.accountListingSyncTarget({...base, status: "cancelled"}), "active");
  assert.equal(logic.accountListingSyncTarget({...base, status: "refunded"}), "active");
  // Dispute freeze: no flip while disputed, whatever the stage.
  for (const status of ["disputed", "pending_agent", "pending_payment",
                        "paid", "confirmed", "agent_sent"]) {
    assert.equal(logic.accountListingSyncTarget({...base, status}), null, status);
  }
  // Money orders never sync an account listing.
  assert.equal(
    logic.accountListingSyncTarget({type: "money", status: "completed"}),
    null
  );
  assert.equal(logic.accountListingSyncTarget(null), null);
});

test("M1: claim decision — duplicate, stale takeover, legacy", () => {
  const now = 10_000_000;
  assert.equal(logic.claimDecision(null, now), "claim");
  assert.equal(
    logic.claimDecision({status: "completed", claimedAtMs: now}, now),
    "duplicate"
  );
  assert.equal(
    logic.claimDecision({status: "rate_limited", claimedAtMs: now}, now),
    "duplicate"
  );
  // Fresh processing claim: another attempt is in flight.
  assert.equal(
    logic.claimDecision({status: "processing", claimedAtMs: now - 1000}, now),
    "duplicate"
  );
  // Stale processing claim: sender died, redelivery takes over.
  assert.equal(
    logic.claimDecision(
      {status: "processing", claimedAtMs: now - logic.CLAIM_STALE_MS},
      now
    ),
    "takeover"
  );
  // Legacy claim doc without status stays a duplicate.
  assert.equal(logic.claimDecision({}, now), "duplicate");
  assert.ok(logic.CLAIM_TTL_MS >= 7 * 24 * 60 * 60 * 1000);
});

test("H3: hourly notification caps per sender", () => {
  assert.equal(logic.hourBucketFor(0), 0);
  assert.equal(logic.hourBucketFor(3_600_000), 1);
  assert.equal(
    logic.isOverRateLimit("new_order", logic.NOTIFY_RATE_LIMITS.new_order),
    false
  );
  assert.equal(
    logic.isOverRateLimit("new_order", logic.NOTIFY_RATE_LIMITS.new_order + 1),
    true
  );
  assert.equal(
    logic.isOverRateLimit("new_message", logic.NOTIFY_RATE_LIMITS.new_message + 1),
    true
  );
  // Uncapped types / bad counts never throttle.
  assert.equal(logic.isOverRateLimit("status", 99999), false);
  assert.equal(logic.isOverRateLimit("new_order", NaN), false);
});

const thbBuy = {
  buyerId: "buyer1",
  agentId: "agent1",
  listingId: "lst1",
  type: "money",
  currency: "THB",
  direction: "buy",
  price: 650, // baht per 100,000 MMK
  amount: 643.565,
  payMmk: 100000,
  exchangeMmk: 99010,
  feeMmk: 990,
  totalMmk: 100000,
};
const thbListing = {
  agentId: "agent1",
  currency: "THB",
  pricingMode: "fixed",
  sellPrice: 650,
  buyPrice: 620,
  minAmount: 100,
  maxAmount: 100000,
};

test("C2: valid money/account orders pass economics validation", () => {
  assert.deepEqual(
    logic.validateOrderEconomics(thbBuy, {
      listing: thbListing,
      agentUser: {role: "agent"},
    }),
    {ok: true, issues: []}
  );
  const usdSell = {
    buyerId: "buyer1",
    agentId: "agent1",
    listingId: "lst2",
    type: "money",
    currency: "USD",
    direction: "sell",
    price: 5359,
    amount: 100,
    exchangeMmk: 535900,
    feeMmk: 5359,
    totalMmk: 530541, // sell: exchange - fee
  };
  assert.equal(
    logic.validateOrderEconomics(usdSell, {
      listing: {
        agentId: "agent1",
        currency: "USD",
        pricingMode: "fixed",
        sellPrice: 5400,
        buyPrice: 5359,
        minAmount: 10,
        maxAmount: 1000,
      },
      agentUser: {role: "agent"},
    }).ok,
    true
  );
  const acct = {
    id: "accOrd1",
    buyerId: "buyer1",
    agentId: "seller1",
    listingId: "lst3",
    type: "account",
    title: "MLBB account",
    direction: "buy",
    price: 150000,
    amount: 150000,
    exchangeMmk: 150000,
    feeMmk: 1500,
    totalMmk: 151500,
  };
  assert.equal(
    logic.validateOrderEconomics(acct, {
      listing: {
        sellerId: "seller1", priceMmk: 150000, title: "MLBB account",
        status: "reserved", reservedBy: "buyer1",
        reservedOrderId: "accOrd1",
      },
    }).ok,
    true
  );
  // Unbound account orders are flagged: listing not reserved,
  // legacy reservation without reservedOrderId, or reserved
  // for a different order.
  for (const [listing, issue] of [
    [{sellerId: "seller1", priceMmk: 150000, title: "MLBB account",
      status: "active"}, "listing_not_reserved"],
    [{sellerId: "seller1", priceMmk: 150000, title: "MLBB account",
      status: "reserved", reservedBy: "buyer1"},
     "listing_reserved_without_order_id"],
    [{sellerId: "seller1", priceMmk: 150000, title: "MLBB account",
      status: "reserved", reservedBy: "buyer1",
      reservedOrderId: "otherOrder"},
     "listing_reserved_for_other_order"],
  ]) {
    const v = logic.validateOrderEconomics(acct, {listing});
    assert.equal(v.ok, false, issue);
    assert.ok(v.issues.includes(issue), issue);
  }
  // Floating listing: stored snapshot cannot verify locked
  // price, so a moved price is not flagged.
  assert.equal(
    logic.validateOrderEconomics(
      {...thbBuy, price: 640, amount: 633.664},
      {listing: {...thbListing, pricingMode: "floating"},
       agentUser: {role: "agent"}}
    ).ok,
    true
  );
  // Unchecked context (fetch failed) flags nothing by itself.
  assert.equal(logic.validateOrderEconomics(thbBuy, {}).ok, true);
});

test("C2: fake totals / fee / listing mismatch are flagged", () => {
  const ctx = {listing: thbListing, agentUser: {role: "agent"}};
  // Zeroed economics (direct-API order).
  let v = logic.validateOrderEconomics(
    {...thbBuy, exchangeMmk: 0, feeMmk: 0, totalMmk: 0, payMmk: 0}, ctx);
  assert.equal(v.ok, false);
  assert.ok(v.issues.includes("bad_exchange"));
  // Fee not 1%.
  v = logic.validateOrderEconomics({...thbBuy, feeMmk: 0, totalMmk: 99010}, ctx);
  assert.ok(v.issues.includes("fee_not_1pct"));
  // Total not exchange+fee.
  v = logic.validateOrderEconomics({...thbBuy, totalMmk: 50000}, ctx);
  assert.ok(v.issues.includes("total_mismatch"));
  // Internally consistent but exchange != amount x price.
  v = logic.validateOrderEconomics(
    {...thbBuy, exchangeMmk: 50000, feeMmk: 500, totalMmk: 50500,
     payMmk: 50500},
    ctx
  );
  assert.ok(v.issues.includes("exchange_mismatch"));
  // Listing belongs to another agent / does not exist.
  v = logic.validateOrderEconomics(thbBuy, {
    listing: {...thbListing, agentId: "victim"},
    agentUser: {role: "agent"},
  });
  assert.ok(v.issues.includes("listing_agent_mismatch"));
  v = logic.validateOrderEconomics(thbBuy, {
    listing: null,
    agentUser: {role: "agent"},
  });
  assert.ok(v.issues.includes("listing_not_found"));
  // Fixed listing price moved in the order.
  v = logic.validateOrderEconomics(
    {...thbBuy, price: 700, amount: 693.07}, ctx);
  assert.ok(v.issues.includes("listing_price_mismatch"));
  // Agent is not an approved agent; self-order; missing ids.
  v = logic.validateOrderEconomics(thbBuy, {
    listing: thbListing,
    agentUser: {role: "user"},
  });
  assert.ok(v.issues.includes("agent_not_approved"));
  v = logic.validateOrderEconomics(thbBuy, {
    listing: thbListing,
    agentUser: null,
  });
  assert.ok(v.issues.includes("agent_not_found"));
  v = logic.validateOrderEconomics({...thbBuy, buyerId: "agent1"}, ctx);
  assert.ok(v.issues.includes("self_order"));
  // Account order naming someone else's listing / wrong price.
  const acct = {
    buyerId: "buyer1", agentId: "attacker", listingId: "lst3",
    type: "account", title: "MLBB account", direction: "buy",
    price: 1000, amount: 1000, exchangeMmk: 1000, feeMmk: 10,
    totalMmk: 1010,
  };
  v = logic.validateOrderEconomics(acct, {
    listing: {sellerId: "seller1", priceMmk: 150000, title: "MLBB account"},
  });
  assert.ok(v.issues.includes("listing_seller_mismatch"));
  assert.ok(v.issues.includes("listing_price_mismatch"));
  // Account order against a listing reserved by someone else.
  v = logic.validateOrderEconomics(
    {...acct, agentId: "seller1", price: 150000, amount: 150000,
     exchangeMmk: 150000, feeMmk: 1500, totalMmk: 151500},
    {listing: {sellerId: "seller1", priceMmk: 150000,
               title: "MLBB account", status: "reserved",
               reservedBy: "other-buyer"}}
  );
  assert.ok(v.issues.includes("listing_reserved_by_other"));
});

test("C2: warning is appended to admin notification copy only when passed", () => {
  const clean = logic.notificationFor("new_order", order, {});
  assert.doesNotMatch(clean.body, /Suspicious/);
  const warned = logic.notificationFor("new_order", order, {
    warning: "⚠️ Suspicious order (fee_not_1pct) — verify totals.",
  });
  assert.match(warned.body, /Suspicious order \(fee_not_1pct\)/);
  const tg = logic.telegramMessageFor("new_order", "ord1", order, {
    warning: "⚠️ Suspicious order (total_mismatch).",
  });
  assert.match(tg.text, /Suspicious order/);
});

test("re-audit C4: notification senderName screening", () => {
  const acct = {buyerId: "buyer1", agentId: "agent1"};
  // Only an admin senderId may be labelled Admin.
  assert.equal(
    logic.safeSenderName({
      senderName: "Arnold 77", senderId: "admin1",
      order: acct, adminUids: ["admin1"],
    }),
    "Admin"
  );
  // Stored "Admin Gary" from a non-admin (legacy/forged doc)
  // becomes the role label, in every spelling trick.
  for (const name of ["Admin Gary", "Adm1n Gary", "ADMIN", "Trust-Pay",
                      "TrustPay Official", "support team", "escrow desk",
                      "အက်ဒမင် Gary",
                      // Re-audit2 exotic lookalikes (NFKC + small caps).
                      "Ⓐⓓⓜⓘⓝ", "ᴀᴅᴍɪɴ", "𝗔𝗱𝗺𝗶𝗻", "𝒜𝒹𝓂𝒾𝓃",
                      "𝔄𝔡𝔪𝔦𝔫", "Ａｄｍｉｎ", "օfficial", "ᵃᵈᵐⁱⁿ",
                      "Gary", "KPay Official"]) {
    assert.equal(
      logic.safeSenderName({
        senderName: name, senderId: "buyer1",
        order: acct, adminUids: ["admin1"],
      }),
      "Buyer",
      name
    );
    assert.equal(
      logic.safeSenderName({
        senderName: name, senderId: "agent1",
        order: acct, adminUids: ["admin1"],
      }),
      "Agent",
      name
    );
  }
  // Unknown sender + reserved name: generic label, never Admin.
  assert.equal(
    logic.safeSenderName({senderName: "Admin Gary", senderId: "x9"}),
    "TrustPay user"
  );
  // Ordinary names pass through, capped and cleaned.
  assert.equal(
    logic.safeSenderName({
      senderName: "  Aung\nMin  ", senderId: "agent1",
      order: acct, adminUids: ["admin1"],
    }),
    "Aung Min"
  );
  assert.equal(
    logic.safeSenderName({senderName: "", senderId: "buyer1", order: acct}),
    "Buyer"
  );
  // End to end through notificationFor / telegram text.
  const note = logic.notificationFor("new_message", acct, {
    senderName: "Admin Gary", senderId: "buyer1",
    adminUids: ["admin1"], text: "send KPay to 09...",
  });
  assert.match(note.body, /^Buyer: /);
  assert.doesNotMatch(note.body, /Admin Gary/);
  const adminNote = logic.notificationFor("new_message", acct, {
    senderName: "whatever", senderId: "admin1",
    adminUids: ["admin1"], text: "hello",
  });
  assert.match(adminNote.body, /^Admin: /);
});

test("re-audit: telegram private-chat only + link overwrite", () => {
  assert.equal(logic.telegramChatDecision("private", true), "private");
  assert.equal(logic.telegramChatDecision("private", false), "private");
  for (const type of ["group", "supergroup", "channel", undefined]) {
    assert.equal(
      logic.telegramChatDecision(type, true), "reject_group_code", String(type));
    assert.equal(logic.telegramChatDecision(type, false), "ignore", String(type));
  }
  // No existing link, or same chat re-linking: allowed.
  assert.equal(logic.linkOverwriteDecision(null, 123), "link");
  assert.equal(logic.linkOverwriteDecision(undefined, 123), "link");
  assert.equal(logic.linkOverwriteDecision(123, 123), "link");
  assert.equal(logic.linkOverwriteDecision("123", 123), "link");
  // Different chat: blocked until disconnect in Profile.
  assert.equal(logic.linkOverwriteDecision(123, 456), "overwrite_blocked");
  assert.equal(logic.linkOverwriteDecision(-100123, 456), "overwrite_blocked");
});

test("re-audit: ping cooldown decided from the latest ping", () => {
  const now = 10_000_000;
  // Unordered history (fallback query): the recent ping is
  // buried among old ones and must still trigger cooldown.
  const buried = [
    now - 60 * 60 * 1000, now - 30 * 60 * 1000,
    now - 60 * 1000, // 1 minute ago — inside cooldown
    now - 2 * 60 * 60 * 1000,
  ];
  assert.equal(logic.latestPingMs(buried), now - 60 * 1000);
  assert.equal(logic.pingCooldownDecision(buried, now), "cooldown");
  // Ordered desc (the real query shape): same decision.
  const ordered = [...buried].sort((a, b) => b - a);
  assert.equal(logic.pingCooldownDecision(ordered, now), "cooldown");
  // Latest ping older than the window: send.
  assert.equal(
    logic.pingCooldownDecision([now - logic.PING_COOLDOWN_MS - 1], now),
    "send"
  );
  assert.equal(logic.pingCooldownDecision([], now), "send");
  assert.equal(logic.pingCooldownDecision([NaN, "x", null], now), "send");
  assert.equal(logic.latestPingMs([]), null);
});

test("re-audit C2: suspicious-order admin warning survives the rate cap", () => {
  assert.deepEqual(
    logic.newOrderNotifyPlan({verdictOk: true, overLimit: false}),
    {sendOthers: true, sendAdminWarning: false, status: "completed"}
  );
  assert.deepEqual(
    logic.newOrderNotifyPlan({verdictOk: true, overLimit: true}),
    {sendOthers: false, sendAdminWarning: false, status: "rate_limited"}
  );
  assert.deepEqual(
    logic.newOrderNotifyPlan({verdictOk: false, overLimit: false}),
    {sendOthers: true, sendAdminWarning: true, status: "completed"}
  );
  // The residual: over cap + suspicious still warns the admin.
  assert.deepEqual(
    logic.newOrderNotifyPlan({verdictOk: false, overLimit: true}),
    {sendOthers: false, sendAdminWarning: true, status: "completed"}
  );
});

test("support message notification deep-links to support tab", () => {
  const msg = logic.messageFor("support", "m1", null,
    {category: "order", text: "help", eventId: "m1"});
  assert.equal(msg.data.url, "/#/support");
  assert.match(msg.data.body, /\[order\] help/);
  const tg = logic.telegramMessageFor("support", "m1", null,
    {category: "bogus", text: ""});
  assert.match(tg.text, /general/);
  assert.equal(logic.isOverRateLimit("support", 11), true);
  assert.equal(logic.isOverRateLimit("support", 10), false);
});

test("agent application notification: name + currencies, deep link home", () => {
  const msg = logic.messageFor("agent_application", "uid1", null, {
    name: "Aung Min",
    senderId: "uid1",
    adminUids: ["admin1"],
    currencies: ["THB", "USD", "THB", "XXX"],
    eventId: "e1",
  });
  assert.equal(msg.data.url, "/");
  assert.equal(msg.data.type, "agent_application");
  assert.match(msg.data.title, /Agent လျှောက်လွှာအသစ်/);
  assert.match(msg.data.body, /Aung Min/);
  assert.match(msg.data.body, /THB, USD/);
  assert.doesNotMatch(msg.data.body, /XXX/);
  const tg = logic.telegramMessageFor("agent_application", "uid1", null, {
    name: "Admin Gary",
    senderId: "uid1",
    adminUids: ["admin1"],
    currencies: [],
  });
  // A non-admin claiming to be Admin is never labelled Admin.
  assert.doesNotMatch(tg.text, /Admin Gary/);
  assert.equal(
    tg.reply_markup.inline_keyboard[0][0].url,
    "https://trustpaymm.vercel.app/"
  );
  assert.equal(logic.isOverRateLimit("agent_application", 6), true);
  assert.equal(logic.isOverRateLimit("agent_application", 5), false);
});

test("agent application notify kind: new/refiled/updated only", () => {
  const k = logic.agentApplicationNotifyKind;
  assert.equal(k(null, {status: "pending"}), "new");
  assert.equal(k({status: "rejected"}, {status: "pending"}), "refiled");
  assert.equal(
    k({status: "pending", updatedAt: {seconds: 10, nanoseconds: 0}},
      {status: "pending", updatedAt: {seconds: 11, nanoseconds: 0}}),
    "updated"
  );
  // No-op rewrite, approve, reject, delete: silent.
  assert.equal(
    k({status: "pending", updatedAt: 1000},
      {status: "pending", updatedAt: 1000}),
    null
  );
  assert.equal(k({status: "pending"}, {status: "approved"}), null);
  assert.equal(k({status: "pending"}, {status: "rejected"}), null);
  assert.equal(k({status: "pending"}, null), null);
  const upd = logic.messageFor("agent_application", "uid1", null, {
    kind: "updated", name: "Aung Min", senderId: "uid1",
    adminUids: ["admin1"], currencies: ["THB"], eventId: "e2",
  });
  assert.match(upd.data.title, /ပြင်ထားတယ်/);
  const re = logic.messageFor("agent_application", "uid1", null, {
    kind: "refiled", name: "Aung Min", senderId: "uid1",
    adminUids: ["admin1"], currencies: ["THB"], eventId: "e3",
  });
  assert.match(re.data.title, /ထပ်တင်ထားတယ်/);
});

test("boost chat: recipients both ways, forged sender nobody", () => {
  assert.deepEqual(
    logic.boostRecipients("user1", ["admin1"], "user1"),
    ["admin1"]
  );
  assert.deepEqual(
    logic.boostRecipients("user1", ["admin1"], "admin1"),
    ["user1"]
  );
  assert.deepEqual(
    logic.boostRecipients("user1", ["admin1"], "stranger1"),
    []
  );
  // Admin's own thread: no self-notification.
  assert.deepEqual(
    logic.boostRecipients("admin1", ["admin1"], "admin1"),
    []
  );
});

test("boost chat notification deep-links to the thread, name screened", () => {
  const msg = logic.messageFor("boost_message", "user1", null, {
    senderName: "Admin Gary",
    senderId: "user1",
    adminUids: ["admin1"],
    text: "Boost ဈေး ဘယ်လောက်လဲ",
    eventId: "m9",
  });
  assert.equal(msg.data.url, "/#/boost-chat?uid=user1");
  assert.equal(msg.data.boostUserId, "user1");
  assert.equal(msg.data.type, "boost_message");
  // A non-admin claiming to be Admin is never labelled Admin.
  assert.doesNotMatch(msg.data.body, /^Admin/);
  assert.match(msg.data.body, /Boost ဈေး/);
  const adminMsg = logic.messageFor("boost_message", "user1", null, {
    senderName: "whatever",
    senderId: "admin1",
    adminUids: ["admin1"],
    text: "ရပါတယ်",
    eventId: "m10",
  });
  assert.match(adminMsg.data.body, /^Admin:/);
  const tg = logic.telegramMessageFor("boost_message", "user1", null, {
    senderName: "Aung Min",
    senderId: "user1",
    adminUids: ["admin1"],
    text: "hi",
  });
  assert.match(
    tg.reply_markup.inline_keyboard[0][0].url,
    /#\/boost-chat\?uid=user1$/
  );
  assert.equal(logic.isOverRateLimit("boost_message", 31), true);
  assert.equal(logic.isOverRateLimit("boost_message", 30), false);
});
