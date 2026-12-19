// TrustPay notification logic — pure helpers, unit-tested with
// node:test (functions/test/notify.test.js). No Firebase imports
// here so the recipient/text rules can be tested without the
// Admin SDK or a deployed project.
//
// Language: the app stores language per device (localStorage),
// not per user in Firestore, so the sender cannot know each
// recipient's choice. Notifications are therefore concise
// bilingual Myanmar + English, Myanmar first (Gary's users).

"use strict";

function uniqUids(uids) {
  const seen = new Set();
  const out = [];
  for (const uid of uids || []) {
    if (typeof uid !== "string") continue;
    const clean = uid.trim();
    if (!clean || seen.has(clean)) continue;
    seen.add(clean);
    out.push(clean);
  }
  return out;
}

function without(uids, exclude) {
  const drop = new Set(uniqUids(exclude));
  return uniqUids(uids).filter((uid) => !drop.has(uid));
}

/// Participants of an order: buyer, agent, and every admin uid.
function participants(order, adminUids) {
  if (!order) return uniqUids(adminUids);
  return uniqUids([order.buyerId, order.agentId, ...(adminUids || [])]);
}

/// New order -> agent + admin, never the buyer who just placed it.
function newOrderRecipients(order, adminUids) {
  if (!order) return [];
  return without([order.agentId, ...(adminUids || [])], [order.buyerId]);
}

/// New chat message -> the other participants, never the sender.
/// System lines are skipped by the caller.
function messageRecipients(order, adminUids, senderId) {
  return without(participants(order, adminUids), [senderId]);
}

/// Status change -> who needs to act / know next. Firestore
/// triggers carry no actor, so the recipient set is inferred
/// from the transition (the actor is the one who does not need
/// telling). Admin Close lands on 'completed' from any open
/// status, and buyer + agent must both hear about it.
function statusRecipients(order, adminUids, from, to, cancelReason) {
  if (!order || !to || from === to) return [];
  const buyer = order.buyerId;
  const agent = order.agentId;
  const admins = adminUids || [];
  switch (to) {
    case "pending_payment": // agent confirmed price -> buyer pays
      return without([buyer, ...admins], [agent]);
    case "paid": // buyer paid -> agent + admin act next
      return without([agent, ...admins], [buyer]);
    case "confirmed": // admin confirmed -> buyer + agent
      return uniqUids([buyer, agent]);
    case "agent_sent": // agent sent -> buyer + admin
      return without([buyer, ...admins], [agent]);
    case "completed":
      // Buyer tapped Received (from agent_sent) -> agent +
      // admin; admin Close from any other status -> buyer +
      // agent.
      return from === "agent_sent"
        ? without([agent, ...admins], [buyer])
        : uniqUids([buyer, agent]);
    case "refunded":
      return uniqUids([buyer, agent]);
    case "cancelled":
      // Window expiry (money 30m / account 2h): tell everyone.
      if (cancelReason === "expired") {
        return participants(order, admins);
      }
      // Agent/seller reject at pending_agent -> buyer + admin;
      // other cancels -> buyer + agent.
      return from === "pending_agent"
        ? without([buyer, ...admins], [agent])
        : uniqUids([buyer, agent]);
    case "disputed": // anyone may open it; tell everyone
      return participants(order, admins);
    default:
      return uniqUids([buyer, agent]);
  }
}

function orderSummary(order) {
  if (!order) return "";
  // Account orders: title + MMK total instead of currency/rate.
  if (order.type === "account") {
    const title = typeof order.title === "string" ? order.title.trim() : "";
    const total =
      typeof order.totalMmk === "number" && Number.isFinite(order.totalMmk)
        ? `${order.totalMmk.toLocaleString("en-US")} MMK`
        : "";
    return [title, total].filter(Boolean).join(" · ");
  }
  const currency = typeof order.currency === "string" ? order.currency : "";
  const direction =
    order.direction === "sell" ? "Sell" : order.direction === "buy" ? "Buy" : "";
  const amount =
    typeof order.amount === "number" && Number.isFinite(order.amount)
      ? String(order.amount)
      : "";
  return [currency, direction, amount].filter(Boolean).join(" ");
}

const STATUS_TEXT = {
  pending_payment: [
    "ဈေး အတည်ပြုပြီးပါပြီ — ငွေ ပေးချေနိုင်ပါပြီ",
    "Price confirmed — you may pay now",
  ],
  paid: ["ငွေပေးချေပြီးပါပြီ", "Payment marked as paid"],
  confirmed: ["Admin အတည်ပြုပြီးပါပြီ", "Admin confirmed"],
  agent_sent: ["Agent ပို့ပြီးပါပြီ", "Agent sent"],
  completed: ["အော်ဒါ ပြီးဆုံးပါပြီ", "Order completed"],
  cancelled: ["အော်ဒါ ပယ်ဖျက်လိုက်ပါပြီ", "Order cancelled"],
  refunded: ["ငွေ ပြန်အမ်းပြီးပါပြီ", "Order refunded"],
  disputed: ["အငြင်းပွားမှု ဖွင့်လိုက်ပါပြီ", "Dispute opened"],
};

function notificationFor(type, order, extra) {
  const summary = orderSummary(order);
  const suffix = summary ? ` (${summary})` : "";
  switch (type) {
    case "new_order":
      return {
        title: "TrustPay — အော်ဒါအသစ် / New order",
        body: `အော်ဒါအသစ် ရောက်လာပါပြီ${suffix}။ ဈေး အတည်ပြုပေးပါ။ / A new order arrived${suffix}. Please confirm the price.`,
      };
    case "new_message": {
      const sender =
        extra && typeof extra.senderName === "string" && extra.senderName.trim()
          ? extra.senderName.trim()
          : "TrustPay";
      const snippet =
        extra && typeof extra.text === "string"
          ? extra.text.trim().slice(0, 80)
          : "";
      return {
        title: `TrustPay — စာအသစ် / New message`,
        body: snippet ? `${sender}: ${snippet}` : `${sender} — chat မှာ စာအသစ် ရှိပါတယ်။ / New chat message.`,
      };
    }
    case "ping":
      return {
        title: "TrustPay — chat ကြည့်ပေးပါ / Please check the order chat",
        body: `အော်ဒါ chat ကို ကြည့်ပေးပါ${suffix}။ / Please check the order chat${suffix}.`,
      };
    case "status": {
      const pair =
        extra && extra.to === "cancelled" &&
          extra.cancelReason === "expired"
          ? order && order.type === "account"
            ? ["အော်ဒါ ပယ်ဖျက်လိုက်ပါပြီ — ၂ နာရီအတွင်း မပြီးဆုံးခဲ့ပါ",
              "Order cancelled — not completed within 2 hours"]
            : ["အော်ဒါ ပယ်ဖျက်လိုက်ပါပြီ — မိနစ် ၃၀ အတွင်း မပြီးဆုံးခဲ့ပါ",
              "Order cancelled — not completed within 30 minutes"]
          : extra && extra.to === "cancelled" &&
              extra.from === "pending_agent"
            ? ["အော်ဒါ ပယ်ချလိုက်ပါပြီ", "Order rejected"]
          : STATUS_TEXT[extra && extra.to] || [
        "အော်ဒါ အခြေအနေ ပြောင်းသွားပါပြီ",
        "Order status changed",
      ];
      return {
        title: `TrustPay — ${pair[0]} / ${pair[1]}`,
        body: `${pair[0]}${suffix}။ Chat ဖွင့်ကြည့်ပါ။ / ${pair[1]}${suffix}. Open the chat.`,
      };
    }
    default:
      return {
        title: "TrustPay",
        body: "Chat ဖွင့်ကြည့်ပါ။ / Open TrustPay.",
      };
  }
}

/// Alert pattern for background notifications: two short
/// buzzes. Web push cannot play a custom sound file — the
/// sound is the phone/browser default for the site/app — so
/// we maximise the chance it rings: silent:false, a vibrate
/// pattern, renotify on tag replacement, and Urgency: high
/// delivery (Urgency: high header). Whether sound actually
/// plays still depends on the phone's notification settings.
const VIBRATE_PATTERN = [200, 100, 200];

/// One tag per order + notification type: a newer message
/// for the same order replaces the older notification in the
/// shade instead of stacking, and renotify:true makes the
/// replacement ring/vibrate again.
function notificationTag(type, orderId, eventId) {
  const clean = (v) =>
    String(v || "").replace(/[^A-Za-z0-9_-]/g, "").slice(0, 64);
  const t = clean(type) || "update";
  const id = clean(orderId);
  const ev = clean(eventId);
  // Unique per event/message: same-tag replacement can be
  // silently swallowed by some phones (MIUI), so every alert
  // gets a fresh tag and rings as a new notification.
  const base = id ? `trustpay-${t}-${id}` : `trustpay-${t}`;
  return ev ? `${base}-${ev}` : base;
}

/// Dedupe token entries ({uid, token, deviceId?}) by token,
/// keeping the first (device entries are passed before the
/// legacy doc, so pruning targets the device doc). Drops
/// undeliverable tokens.
function dedupeTokenEntries(entries) {
  const seen = new Set();
  const out = [];
  for (const e of entries || []) {
    if (!e || !isDeliverableToken(e.token)) continue;
    const token = e.token.trim();
    if (seen.has(token)) continue;
    seen.add(token);
    out.push({...e, token});
  }
  return out;
}

/// DATA-ONLY FCM message (2026-12-16 fix). Evidence: a manual
/// console notification arrived on Gary's phone, but the real
/// function message (top-level notification + webpush.notification
/// with vibrate/tag/renotify/silent, SW returning early to rely
/// on SDK auto-display) logged success=2 yet showed nothing.
/// So the sender no longer asks the SDK to auto-display: no
/// top-level notification, no webpush.notification, no
/// fcmOptions link. Title/body travel in data (all strings,
/// as FCM requires) and the service worker is the single
/// display path — showNotification with vibrate, silent:false,
/// renotify, tag, icon/badge. Foreground reads data title/body
/// for the banner + chime. Only delivery headers remain here:
/// Urgency high, TTL 24h (still worth delivering after the
/// phone comes back online, but not forever).
function messageFor(type, orderId, order, extra) {
  const note = notificationFor(type, order, extra);
  return {
    data: {
      title: String(note.title),
      body: String(note.body),
      url: deepLink(orderId),
      orderId: String(orderId || ""),
      type: String(type || ""),
      tag: notificationTag(type, orderId, extra && extra.eventId),
    },
    webpush: {headers: {Urgency: "high", TTL: "86400"}},
  };
}

/// Deep link the existing client already handles: foreground
/// banner maps any data.url containing 'escrow' to the Orders
/// tab; the service worker opens data.url on background tap.
function deepLink(orderId) {
  const id = typeof orderId === "string" ? orderId.trim() : "";
  return id ? `/#/escrow?orderId=${encodeURIComponent(id)}` : "/#/escrow";
}


/// Real FCM registration tokens are long; the old 22-char
/// Firebase Installation IDs stored by an earlier bug are not
/// deliverable and must be skipped, not sent to.
function isDeliverableToken(token) {
  return typeof token === "string" && token.trim().length >= 50;
}

const PRUNE_CODES = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
  "messaging/invalid-argument",
]);

function shouldPrune(errorCode) {
  return PRUNE_CODES.has(errorCode);
}

// ---------- Telegram notifications ----------
// PWA push sound / screen-off delivery proved unreliable on
// Gary's Xiaomi (2026-12-16), so the same alerts also go to
// Telegram (native app, rings reliably). Users link once via
// a one-time code (Profile -> Connect Telegram -> bot Start).

const APP_ORIGIN = "https://trustpay-ashen.vercel.app";

/// Parses a bot "/start <code>" message. Returns the code or
/// null for anything else (plain /start, other commands).
function parseStartCode(text) {
  if (typeof text !== "string") return null;
  const m = text.trim().match(/^\/start(?:@\w+)?\s+([A-Za-z0-9_-]{8,64})$/);
  return m ? m[1] : null;
}

/// Link-code verdict for the webhook. `doc` is the stored
/// telegramLinkCodes data (or null), `nowMs` epoch millis;
/// expiresAt may be a Firestore Timestamp, Date, or millis.
function linkCodeStatus(doc, nowMs) {
  if (!doc || typeof doc.uid !== "string" || !doc.uid) return "missing";
  if (doc.used === true) return "used";
  const exp =
    doc.expiresAt && typeof doc.expiresAt.toMillis === "function"
      ? doc.expiresAt.toMillis()
      : doc.expiresAt instanceof Date
        ? doc.expiresAt.getTime()
        : typeof doc.expiresAt === "number"
          ? doc.expiresAt
          : NaN;
  if (!Number.isFinite(exp) || exp <= nowMs) return "expired";
  return "ok";
}

/// Telegram message for the same alert FCM sends: bilingual
/// title/body (same text, incl. the same 80-char chat
/// snippet — nothing more) plus an inline button opening the
/// escrow chat in the PWA.
function telegramMessageFor(type, orderId, order, extra) {
  const note = notificationFor(type, order, extra);
  return {
    text: `${note.title}\n${note.body}`,
    reply_markup: {
      inline_keyboard: [
        [{text: "TrustPay ဖွင့်ရန် / Open TrustPay",
          url: APP_ORIGIN + deepLink(orderId)}],
      ],
    },
  };
}

/// Maps recipient uids to linked Telegram chats. `links` is a
/// {uid: chatId} object read from telegramLinks; unlinked
/// recipients are simply skipped.
function telegramTargets(uids, links) {
  const out = [];
  for (const uid of uniqUids(uids)) {
    const chatId = links ? links[uid] : null;
    if (typeof chatId === "number" && Number.isFinite(chatId)) {
      out.push({uid, chatId});
    } else if (typeof chatId === "string" && /^-?\d+$/.test(chatId)) {
      out.push({uid, chatId: Number(chatId)});
    }
  }
  return out;
}

/// Bot API failure that means the link is dead: user blocked
/// the bot (403) or the chat no longer exists (400 chat not
/// found). Those links are removed so we stop sending.
function shouldRemoveTelegramLink(status, description) {
  if (status === 403) return true;
  return (
    status === 400 &&
    typeof description === "string" &&
    /chat not found/i.test(description)
  );
}


/// Chat ping -> the OTHER participants, never the sender.
function pingRecipients(order, adminUids, senderId) {
  return without(participants(order, adminUids), [senderId]);
}

const PING_COOLDOWN_MS = 5 * 60 * 1000;

/// True when a ping from the same sender on the same order
/// already went out inside the cooldown window. `previousMs`
/// are createdAt millis of earlier pings (excluding this one).
function pingOnCooldown(previousMs, nowMs) {
  return (previousMs || []).some(
    (ms) => Number.isFinite(ms) && nowMs - ms < PING_COOLDOWN_MS &&
      nowMs - ms >= 0
  );
}

module.exports = {
  uniqUids,
  participants,
  newOrderRecipients,
  messageRecipients,
  statusRecipients,
  orderSummary,
  notificationFor,
  VIBRATE_PATTERN,
  notificationTag,
  dedupeTokenEntries,
  messageFor,
  deepLink,
  isDeliverableToken,
  shouldPrune,
  parseStartCode,
  linkCodeStatus,
  telegramMessageFor,
  telegramTargets,
  shouldRemoveTelegramLink,
  pingRecipients,
  pingOnCooldown,
  PING_COOLDOWN_MS,
};
