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
  // Admin Close from any open status -> buyer + agent.
  for (const from of ["pending_payment", "paid", "confirmed", "agent_sent"]) {
    assert.deepEqual(
      logic.statusRecipients(order, admins, from, "completed"),
      ["buyer1", "agent1"],
      from
    );
  }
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
  assert.match(logic.webPushLink("abc123"), /^https:\/\/trustpay-ashen\.vercel\.app\/#\/escrow/);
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

test("webpush config rings: urgency, vibrate, renotify, not silent", () => {
  const note = logic.notificationFor("new_message", order, {text: "hi"});
  const cfg = logic.webPushConfig("new_message", "order42", note);
  assert.equal(cfg.headers.Urgency, "high");
  assert.equal(cfg.headers.TTL, "86400");
  assert.equal(cfg.notification.title, note.title);
  assert.equal(cfg.notification.body, note.body);
  assert.equal(cfg.notification.silent, false);
  assert.equal(cfg.notification.renotify, true);
  assert.deepEqual(cfg.notification.vibrate, [200, 100, 200]);
  assert.equal(cfg.notification.tag, "trustpay-new_message-order42");
  assert.match(cfg.fcmOptions.link, /orderId=order42/);
  // Tag is per order+type, sanitised, with a safe fallback.
  assert.equal(
    logic.notificationTag("status", "a/b c"),
    "trustpay-status-abc"
  );
  assert.equal(logic.notificationTag("", ""), "trustpay-update");
});
