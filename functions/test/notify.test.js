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
    "https://trustpay-ashen.vercel.app/#/escrow?orderId=order42"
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
