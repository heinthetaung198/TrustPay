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

/// Re-audit C4 residual: screen a chat senderName before it is
/// put in a push/Telegram notification. Rules already bind
/// senderName to the caller's own name for NEW messages, but
/// legacy docs (or any future rules gap) must not let a stored
/// "Admin Gary" / "TrustPay Official" reach a phone. The label
/// is derived, not trusted:
///  - senderId is an admin uid -> 'Admin Gary' (only Gary).
///  - a reserved-looking name (admin/trustpay/official/
///    support/moderator/system/escrow, incl. simple leetspeak
///    and separator tricks like Adm1n / Trust-Pay) from anyone
///    else -> role label ('Buyer' / 'Agent' / 'TrustPay user').
///  - otherwise the stored name, control chars stripped and
///    capped at 60 chars; empty -> role label.
function safeSenderName({senderName, senderId, order, adminUids} = {}) {
  const admins = uniqUids(adminUids);
  if (typeof senderId === "string" && admins.includes(senderId)) {
    return "Admin";
  }
  const roleLabel =
    order && senderId && senderId === order.buyerId
      ? "Buyer"
      : order && senderId && senderId === order.agentId
        ? "Agent"
        : "TrustPay user";
  if (typeof senderName !== "string") return roleLabel;
  const clean = senderName
    .replace(/[\u0000-\u001f\u007f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 60);
  if (!clean) return roleLabel;
  // Fold leetspeak + drop separators so Adm1n, Trust-Pay,
  // 4dmin, supp0rt etc. cannot slip past the substring screen.
  // NFKC first (re-audit2 exotic lookalikes): circled
  // Ⓐⓓⓜⓘⓝ, mathematical 𝗔𝗱𝗺𝗶𝗻 / 𝒜𝒹𝓂𝒾𝓃, fullwidth and
  // superscript/subscript letters all fold to ASCII. Small
  // caps (ᴀᴅᴍɪɴ) and Armenian օ do NOT fold under NFKC, so
  // they are mapped explicitly; bidi controls are stripped
  // by the separator drop below and also from `clean`.
  const smallCaps = {
    "ᴀ": "a", "ᴄ": "c", "ᴅ": "d", "ᴇ": "e", "ᴊ": "j",
    "ᴋ": "k", "ᴍ": "m", "ᴏ": "o", "ᴘ": "p", "ᴛ": "t",
    "ᴜ": "u", "ᴠ": "v", "ᴡ": "w", "ᴢ": "z", "ɪ": "i",
    "ɴ": "n", "ʙ": "b", "ʀ": "r", "ʏ": "y", "ɢ": "g",
    "ʜ": "h", "ʟ": "l", "ꜰ": "f", "ꜱ": "s", "օ": "o",
    "ս": "u", "ո": "n",
  };
  const folded = clean
    .normalize("NFKC")
    .toLowerCase()
    .replace(/[ᴀᴄᴅᴇᴊᴋᴍᴏᴘᴛᴜᴠᴡᴢɪɴʙʀʏɢʜʟꜰꜱօսո]/g,
      (ch) => smallCaps[ch] || ch)
    .replace(/[@4]/g, "a")
    .replace(/[1!|]/g, "i")
    .replace(/3/g, "e")
    .replace(/0/g, "o")
    .replace(/[5$]/g, "s")
    .replace(/7/g, "t")
    .replace(/[^a-z0-9\u1000-\u109f]/g, "");
  const reserved = [
    "admin", "trustpay", "official", "support", "moderator",
    "system", "escrow", "gary", "kpay", "kbzpay", "အက်ဒမင်",
  ];
  if (reserved.some((w) => folded.includes(w))) return roleLabel;
  return clean;
}

function notificationFor(type, order, extra) {
  const note = notificationBase(type, order, extra);
  // Defense-in-depth warning (suspicious order economics,
  // audit C2): appended only when the caller passes it, which
  // index.js does for the ADMIN copy of a new-order alert —
  // the agent/seller copy stays clean.
  if (extra && typeof extra.warning === "string" && extra.warning.trim()) {
    return {...note, body: `${note.body} ${extra.warning.trim()}`};
  }
  return note;
}

function notificationBase(type, order, extra) {
  const summary = orderSummary(order);
  const suffix = summary ? ` (${summary})` : "";
  switch (type) {
    case "new_order":
      return {
        title: "TrustPay — အော်ဒါအသစ် / New order",
        body: `အော်ဒါအသစ် ရောက်လာပါပြီ${suffix}။ ဈေး အတည်ပြုပေးပါ။ / A new order arrived${suffix}. Please confirm the price.`,
      };
    case "new_message": {
      // Re-audit C4 residual: never trust the stored senderName
      // in a notification. A legacy/forged message claiming to
      // be "Admin Gary" (or TrustPay/official/support/…) must
      // not reach a phone as if it were the platform. Only a
      // senderId that resolves to an admin uid may be labelled
      // Admin Gary; everyone else gets their screened name or
      // a role label. See safeSenderName.
      const sender = safeSenderName({
        senderName: extra && extra.senderName,
        senderId: extra && extra.senderId,
        order,
        adminUids: extra && extra.adminUids,
      });
      const snippet =
        extra && typeof extra.text === "string"
          ? extra.text.trim().slice(0, 80)
          : "";
      return {
        title: `TrustPay — စာအသစ် / New message`,
        body: snippet ? `${sender}: ${snippet}` : `${sender} — chat မှာ စာအသစ် ရှိပါတယ်။ / New chat message.`,
      };
    }
    case "support": {
      const cat = ["general","order","payment","account","agent","other"]
        .includes(extra && extra.category) ? extra.category : "general";
      const snippet = extra && typeof extra.text === "string"
        ? extra.text.trim().slice(0, 80) : "";
      return {
        title: "TrustPay — Support စာအသစ် / New support message",
        body: snippet ? `[${cat}] ${snippet}` :
          `Support form မှာ စာအသစ် ရှိပါတယ် (${cat})။ / New support message (${cat}).`,
      };
    }
    case "agent_application": {
      // Applicant name is screened like a chat senderName: a
      // stored "Admin Gary" must never reach Admin's phone as
      // if it were the platform. Currencies are allowlisted.
      const name = safeSenderName({
        senderName: extra && extra.name,
        senderId: extra && extra.senderId,
        order: null,
        adminUids: extra && extra.adminUids,
      });
      const allowed = ["USD", "THB", "KRW", "MYR", "SGD"];
      const currencies = [...new Set(
        (Array.isArray(extra && extra.currencies)
          ? extra.currencies : [])
          .filter((c) => allowed.includes(c))
      )];
      const cur = currencies.length ? currencies.join(", ") : "-";
      const kind = extra && extra.kind;
      if (kind === "updated") {
        return {
          title: "TrustPay — Agent လျှောက်လွှာ ပြင်ထားတယ် / Agent application updated",
          body: `${name} — လျှောက်လွှာ အချက်အလက် ပြင်ထားပါတယ် (${cur})။ Admin Panel မှာ စစ်ပေးပါ။ / ${name} updated their agent application (${cur}). Please review in Admin Panel.`,
        };
      }
      if (kind === "refiled") {
        return {
          title: "TrustPay — Agent လျှောက်လွှာ ထပ်တင်ထားတယ် / Agent application re-filed",
          body: `${name} — Agent လျှောက်လွှာ ထပ်တင်ထားပါတယ် (${cur})။ Admin Panel မှာ စစ်ပေးပါ။ / ${name} re-filed their agent application (${cur}). Please review in Admin Panel.`,
        };
      }
      return {
        title: "TrustPay — Agent လျှောက်လွှာအသစ် / New agent application",
        body: `${name} — Agent လျှောက်ထားပါတယ် (${cur})။ Admin Panel မှာ စစ်ပေးပါ။ / ${name} applied to be an agent (${cur}). Please review in Admin Panel.`,
      };
    }
    case "boost_message": {
      const sender = safeSenderName({
        senderName: extra && extra.senderName,
        senderId: extra && extra.senderId,
        order: null,
        adminUids: extra && extra.adminUids,
      });
      const snippet =
        extra && typeof extra.text === "string"
          ? extra.text.trim().slice(0, 80)
          : "";
      return {
        title: "TrustPay — Boost chat စာအသစ် / New Boost chat message",
        body: snippet
          ? `${sender}: ${snippet}`
          : `${sender} — Boost chat မှာ စာအသစ် ရှိပါတယ်။ / New Boost chat message.`,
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
/// Agent application write -> which Admin alert (Gary
/// 2026-12-30 bug: create-only trigger missed re-files, so a
/// pending user who re-applied never alerted Admin).
/// 'new' = created pending; 'refiled' = status became pending
/// from non-pending (rejected -> pending); 'updated' =
/// pending overwritten with a newer updatedAt (details edited
/// while pending). Anything else (approve/reject/delete/no-op
/// rewrite) -> null. Caller rate-caps per applicant.
function agentApplicationNotifyKind(before, after) {
  if (!after || after.status !== "pending") return null;
  if (!before) return "new";
  if (before.status !== "pending") return "refiled";
  const ms = (v) => {
    if (!v) return 0;
    if (typeof v.toMillis === "function") return v.toMillis();
    if (typeof v.seconds === "number") {
      return v.seconds * 1000 + Math.floor((v.nanoseconds || 0) / 1e6);
    }
    if (typeof v === "number") return v;
    const parsed = Date.parse(v);
    return Number.isNaN(parsed) ? 0 : parsed;
  };
  return ms(after.updatedAt) > ms(before.updatedAt) ? "updated" : null;
}

function messageFor(type, orderId, order, extra) {
  const note = notificationFor(type, order, extra);
  return {
    data: {
      title: String(note.title),
      body: String(note.body),
      url: notificationUrl(type, orderId),
      orderId: String(orderId || ""),
      boostUserId: type === "boost_message" ? String(orderId || "") : "",
      type: String(type || ""),
      tag: notificationTag(type, orderId, extra && extra.eventId),
    },
    webpush: {headers: {Urgency: "high", TTL: "86400"}},
  };
}

/// Deep link the existing client already handles: foreground
/// banner maps any data.url containing 'escrow' to the Orders
/// tab; the service worker opens data.url on background tap.
function notificationUrl(type, orderId) {
  if (type === "support") return "/#/support";
  // No Admin Panel hash route in the client: open Home,
  // where the Admin Panel shortcut sits in the hero.
  if (type === "agent_application") return "/";
  if (type === "boost_message") {
    const id = typeof orderId === "string" ? orderId.trim() : "";
    return id
      ? `/#/boost-chat?uid=${encodeURIComponent(id)}`
      : "/#/boost-chat";
  }
  return deepLink(orderId);
}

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

const APP_ORIGIN = "https://trustpaymm.vercel.app";

/// Parses a bot "/start <code>" message. Returns the code or
/// null for anything else (plain /start, other commands).
function parseStartCode(text) {
  if (typeof text !== "string") return null;
  const m = text.trim().match(/^\/start(?:@\w+)?\s+([A-Za-z0-9_-]{8,64})$/);
  return m ? m[1] : null;
}

const LINK_CODE_TTL_MS = 15 * 60 * 1000;

function toMillis(v) {
  return v && typeof v.toMillis === "function"
    ? v.toMillis()
    : v instanceof Date
      ? v.getTime()
      : typeof v === "number"
        ? v
        : NaN;
}

/// Link-code verdict for the webhook. `doc` is the stored
/// telegramLinkCodes data (or null), `nowMs` epoch millis.
/// Expiry is derived from the SERVER-stamped createdAt + 15m
/// (audit H1): the client-written expiresAt is never trusted
/// when createdAt exists, so a forged far-future expiresAt
/// cannot extend a code and a skewed client clock cannot kill
/// a fresh one. Legacy codes without createdAt fall back to
/// expiresAt (Timestamp, Date, or millis).
function linkCodeStatus(doc, nowMs) {
  if (!doc || typeof doc.uid !== "string" || !doc.uid) return "missing";
  if (doc.used === true) return "used";
  const created = toMillis(doc.createdAt);
  const exp = Number.isFinite(created)
    ? created + LINK_CODE_TTL_MS
    : toMillis(doc.expiresAt);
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
          url: APP_ORIGIN + notificationUrl(type, orderId)}],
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

/// Boost Admin chat -> the other side, never the sender:
/// a user message alerts every admin; an Admin reply alerts
/// the thread owner. Anyone else (forged sender) alerts
/// nobody — index.js also checks senderRole consistency.
function boostRecipients(threadUserId, adminUids, senderId) {
  const admins = uniqUids(adminUids);
  if (typeof senderId !== "string" || !senderId) return [];
  if (admins.includes(senderId)) {
    return without([threadUserId], [senderId]);
  }
  if (senderId === threadUserId) return without(admins, [senderId]);
  return [];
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

/// Re-audit Medium 6: the cooldown decision must be made from
/// the LATEST earlier ping, however the rows came back. The
/// old unordered limit(50) query could return 50 old claims
/// and miss the recent one once history grew, bypassing the
/// cooldown. index.js now queries ORDER BY createdAt DESC
/// (server-stamped claim time) LIMIT 5 — composite index
/// notificationEvents(senderId, type, orderId, createdAt
/// DESC), see SECURITY.md — and this helper additionally
/// sorts defensively so an unordered fallback result (index
/// still building) still decides from the newest row present.
function latestPingMs(previousMs) {
  let latest = null;
  for (const ms of previousMs || []) {
    if (Number.isFinite(ms) && (latest === null || ms > latest)) {
      latest = ms;
    }
  }
  return latest;
}

function pingCooldownDecision(previousMs, nowMs) {
  const latest = latestPingMs(previousMs);
  if (latest === null || !Number.isFinite(nowMs)) return "send";
  const age = nowMs - latest;
  return age >= 0 && age < PING_COOLDOWN_MS ? "cooldown" : "send";
}

/// Re-audit Medium 5: Telegram linking is PRIVATE-chat only.
/// Redeeming a code in a group/supergroup/channel would send
/// every order alert (amounts, chat snippets) to the whole
/// group. Decision for an incoming webhook message:
///  - 'private' chat -> handle normally.
///  - non-private WITH a /start code -> 'reject_group_code':
///    reply in that chat that linking must happen in a private
///    chat with the bot; the code is NOT consumed, so the user
///    can immediately reuse the same link privately.
///  - non-private without a code -> 'ignore' (never spam a
///    group the bot was added to).
function telegramChatDecision(chatType, hasCode) {
  if (chatType === "private") return "private";
  return hasCode ? "reject_group_code" : "ignore";
}

/// Re-audit Medium 5b: link overwrite. If the uid is already
/// linked to a DIFFERENT chat, a new code must not silently
/// move alerts there (a leaked/shared code could hijack the
/// alert stream). The user disconnects in TrustPay Profile
/// first (rules allow deleting their own telegramLinks doc),
/// then links again. Same chat re-linking is fine (refresh).
/// Returns 'link' | 'overwrite_blocked'.
function linkOverwriteDecision(existingChatId, newChatId) {
  const existing =
    typeof existingChatId === "number" && Number.isFinite(existingChatId)
      ? existingChatId
      : typeof existingChatId === "string" &&
          /^-?\d+$/.test(existingChatId)
        ? Number(existingChatId)
        : null;
  if (existing === null) return "link";
  return existing === newChatId ? "link" : "overwrite_blocked";
}

/// Re-audit C2 residual: a suspicious-order ADMIN WARNING must
/// not be lost to the per-buyer notification rate cap. The
/// cap exists to stop phone flooding; the one alert Gary must
/// see (verify totals before money moves) is exempt. Plan:
///  - clean + under cap: notify everyone.
///  - clean + over cap: notify nobody (rate_limited).
///  - suspicious + under cap: others clean copy, admin warning.
///  - suspicious + over cap: admin warning ONLY.
function newOrderNotifyPlan({verdictOk, overLimit} = {}) {
  if (verdictOk) {
    return overLimit
      ? {sendOthers: false, sendAdminWarning: false, status: "rate_limited"}
      : {sendOthers: true, sendAdminWarning: false, status: "completed"};
  }
  return overLimit
    ? {sendOthers: false, sendAdminWarning: true, status: "completed"}
    : {sendOthers: true, sendAdminWarning: true, status: "completed"};
}

// ---------- Security fixes (audit 2026-12-19, area B) ----------

const crypto = require("node:crypto");

/// H5: admin identity is email-only. A `role:'admin'` user doc
/// alone must never receive admin notifications (one wrong /
/// forged role field would leak every order alert). index.js
/// resolves these emails to uids via Firebase Auth
/// (getUserByEmail), never via the users collection.
const ADMIN_EMAILS = Object.freeze(["arn0ld190487@gmail.com"]);

function isAdminEmail(email) {
  return (
    typeof email === "string" &&
    ADMIN_EMAILS.includes(email.trim().toLowerCase())
  );
}

/// H2: constant-time secret comparison for the Telegram
/// webhook header. Both sides are hashed first so neither
/// length nor content leaks through timing.
function constantTimeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || !a || !b) {
    return false;
  }
  const ha = crypto.createHash("sha256").update(a).digest();
  const hb = crypto.createHash("sha256").update(b).digest();
  return crypto.timingSafeEqual(ha, hb);
}

/// C2 + re-audit High 2 guard: may notifyOrderStatus flip
/// this account listing to sold (order completed) / back to
/// active (order cancelled/refunded) for this order? ONLY
/// when ALL of these bind the listing to THIS order:
///  - listing still 'reserved',
///  - listing.sellerId == order.agentId (seller slot),
///  - listing.reservedBy == order.buyerId (present, exact),
///  - listing.reservedOrderId == order.id (present, exact).
/// reservedOrderId is stamped only by the reserveAccountOrder
/// function (Admin SDK) in the same transaction that creates
/// the order, so a second/crafted order from the same buyer
/// can no longer flip a listing mid-escrow. LEGACY listings
/// reserved before reservedOrderId existed (missing/empty
/// stamp) NEVER auto-flip: the sync is blocked, the order is
/// flagged, and Gary releases/marks the listing manually
/// (admin rules clause) after checking the trade. That is
/// deliberate — guessing which order a legacy reservation
/// belongs to is how a listing gets sold/reactivated wrongly.
function canSyncAccountListing(order, listing) {
  if (!order || !listing) return false;
  if (listing.status !== "reserved") return false;
  if (
    typeof listing.sellerId !== "string" ||
    !listing.sellerId ||
    listing.sellerId !== order.agentId
  ) {
    return false;
  }
  if (
    typeof listing.reservedBy !== "string" ||
    !listing.reservedBy ||
    listing.reservedBy !== order.buyerId
  ) {
    return false;
  }
  if (
    typeof listing.reservedOrderId !== "string" ||
    !listing.reservedOrderId ||
    typeof order.id !== "string" ||
    !order.id ||
    listing.reservedOrderId !== order.id
  ) {
    return false;
  }
  return true;
}

/// Which listing status a terminal account order syncs to.
/// completed -> 'sold'; cancelled/refunded -> 'active';
/// anything else (incl. disputed — the reservation must stay
/// frozen while Gary resolves it) -> null, no flip. An admin
/// Close to 'completed' is therefore the explicit "sold"
/// choice; resolving a dispute to cancelled/refunded is the
/// explicit "back to active" choice.
function accountListingSyncTarget(order) {
  if (!order || order.type !== "account") return null;
  if (order.status === "completed") return "sold";
  if (order.status === "cancelled" || order.status === "refunded") {
    return "active";
  }
  return null;
}

/// M1: claim lifecycle. A claim doc is created with
/// status:'processing' + claimedAtMs + expiresAt (TTL). On
/// send success it becomes 'completed' (or a suppression
/// status); on send failure index.js DELETES it so the
/// trigger redelivery can retry instead of the alert being
/// lost forever. If the function died mid-send, a
/// 'processing' claim older than CLAIM_STALE_MS (well past
/// the 30s function timeout) may be taken over by a
/// redelivery. Legacy claim docs (no status) stay duplicates,
/// exactly as before.
const CLAIM_STALE_MS = 5 * 60 * 1000;
const CLAIM_TTL_MS = 30 * 24 * 60 * 60 * 1000;

function claimDecision(existing, nowMs) {
  if (!existing) return "claim";
  if (existing.status !== "processing") return "duplicate";
  const claimedAt = existing.claimedAtMs;
  if (
    Number.isFinite(claimedAt) &&
    Number.isFinite(nowMs) &&
    nowMs - claimedAt >= CLAIM_STALE_MS
  ) {
    return "takeover";
  }
  return "duplicate";
}

/// H3: per-sender hourly notification caps, counted over
/// notificationEvents claim docs (senderId + type +
/// hourBucket, all equality filters — no composite index).
/// This throttles NOTIFICATIONS only: the order/message
/// itself is already written and still shows in the app; it
/// stops one farmed account flooding agent/admin phones
/// (FCM + Telegram) and Blaze invocations. Caps are generous
/// vs real use (a busy agent replying across chats) and the
/// count includes the current event. Best-effort under
/// concurrency: simultaneous events can overshoot slightly.
const NOTIFY_RATE_LIMITS = Object.freeze({
  new_order: 20, // per buyer per hour
  new_message: 120, // per sender per hour
  support: 10, // per sender per hour
  agent_application: 5, // per applicant per hour
  boost_message: 30, // per sender per hour
});

function hourBucketFor(nowMs) {
  return Math.floor(nowMs / (60 * 60 * 1000));
}

function isOverRateLimit(type, countIncludingCurrent) {
  const cap = NOTIFY_RATE_LIMITS[type];
  if (!cap || !Number.isFinite(countIncludingCurrent)) return false;
  return countIncludingCurrent > cap;
}

/// C2 defense-in-depth: validate a new order's economics and
/// listing/agent linkage server-side. This does NOT block the
/// order (rules are the enforcement layer); it flags
/// suspicious orders (orderFlags doc + warning on the admin
/// notification) so Gary verifies totals before money moves.
///
/// context.listing / context.agentUser: undefined = not
/// checked (fetch failed — unknown, do not flag), null =
/// checked and NOT FOUND (flag), object = the doc data.
/// Money model (client data.dart): fee = 1% of exchangeMmk;
/// buy/account total = exchange + fee (buy payMmk = total);
/// sell total = exchange - fee. Exchange = amount x MMK-per-
/// unit, where THB price is baht per 100,000 MMK (inverted)
/// and other currencies are MMK per 1 unit.
function validateOrderEconomics(order, context) {
  const issues = [];
  const ctx = context || {};
  if (!order || typeof order !== "object") {
    return {ok: false, issues: ["missing_order"]};
  }
  const num = (v) =>
    typeof v === "number" && Number.isFinite(v) ? v : null;
  const buyerId = typeof order.buyerId === "string" ? order.buyerId : "";
  const agentId = typeof order.agentId === "string" ? order.agentId : "";
  if (!buyerId) issues.push("missing_buyer");
  if (!agentId) issues.push("missing_agent");
  if (buyerId && buyerId === agentId) issues.push("self_order");

  const isAccount = order.type === "account";
  if (!isAccount && order.direction !== "buy" &&
      order.direction !== "sell") {
    issues.push("bad_direction");
  }
  const amount = num(order.amount);
  const price = num(order.price);
  const exchange = num(order.exchangeMmk);
  const fee = num(order.feeMmk);
  const total = num(order.totalMmk);
  if (amount === null || amount <= 0) issues.push("bad_amount");
  if (price === null || price <= 0) issues.push("bad_price");
  if (exchange === null || fee === null || total === null) {
    issues.push("missing_economics");
  } else {
    if (exchange <= 0) issues.push("bad_exchange");
    if (fee < 0 || total < 0) issues.push("negative_money");
    // 1% fee, tolerance for client rounding (buy fee is
    // pay - round(pay/1.01), within ~1 MMK of exact 1%).
    if (exchange > 0 &&
        Math.abs(fee - exchange * 0.01) >
          Math.max(2, exchange * 0.001)) {
      issues.push("fee_not_1pct");
    }
    const expectedTotal =
      isAccount || order.direction !== "sell"
        ? exchange + fee
        : exchange - fee;
    if (Math.abs(total - expectedTotal) > 2) {
      issues.push("total_mismatch");
    }
    const pay = num(order.payMmk);
    if (!isAccount && order.direction === "buy" && pay !== null &&
        Math.abs(pay - total) > 2) {
      issues.push("pay_mismatch");
    }
    // Exchange vs amount x price (catches fake totals whose
    // fee/total math is internally consistent).
    if (amount !== null && amount > 0 && price !== null && price > 0 &&
        exchange > 0) {
      let expectedExchange = null;
      if (isAccount) {
        expectedExchange = amount; // amount = priceMmk
        if (Math.abs(price - amount) > 2) {
          issues.push("account_price_mismatch");
        }
      } else if (order.currency === "THB") {
        expectedExchange = amount * (100000 / price);
      } else if (["USD", "KRW", "MYR", "SGD"].includes(order.currency)) {
        expectedExchange = amount * price;
      } else {
        issues.push("unknown_currency");
      }
      if (expectedExchange !== null &&
          Math.abs(exchange - expectedExchange) >
            Math.max(2, expectedExchange * 0.005)) {
        issues.push("exchange_mismatch");
      }
    }
  }

  // Listing linkage.
  const listingId =
    typeof order.listingId === "string" ? order.listingId : "";
  if (!listingId) {
    issues.push("missing_listing_id");
  } else if (ctx.listing === null) {
    issues.push("listing_not_found");
  } else if (ctx.listing && typeof ctx.listing === "object") {
    const listing = ctx.listing;
    if (isAccount) {
      if (listing.sellerId !== agentId) {
        issues.push("listing_seller_mismatch");
      }
      const priceMmk = num(listing.priceMmk);
      if (priceMmk !== null && exchange !== null &&
          Math.abs(priceMmk - exchange) > 2) {
        issues.push("listing_price_mismatch");
      }
      if (typeof listing.title === "string" && listing.title &&
          typeof order.title === "string" &&
          order.title !== listing.title) {
        issues.push("listing_title_mismatch");
      }
      // The reserveAccountOrder function stamps reservedBy ==
      // buyer AND reservedOrderId == this order in the same
      // transaction that creates the order. Anything else at
      // notify time means this order did not reserve the
      // listing through the function (crafted / legacy order):
      // flag it so Gary verifies before money moves. The
      // listing will also refuse to auto-sync on completion
      // (canSyncAccountListing) until he resolves it manually.
      if (listing.status !== "reserved") {
        issues.push("listing_not_reserved");
      } else if (listing.reservedBy !== buyerId) {
        issues.push("listing_reserved_by_other");
      } else if (
        typeof listing.reservedOrderId !== "string" ||
        !listing.reservedOrderId
      ) {
        issues.push("listing_reserved_without_order_id");
      } else if (
        typeof order.id === "string" && order.id &&
        listing.reservedOrderId !== order.id
      ) {
        issues.push("listing_reserved_for_other_order");
      }
    } else {
      if (listing.agentId !== agentId) {
        issues.push("listing_agent_mismatch");
      }
      if (typeof listing.currency === "string" && listing.currency &&
          listing.currency !== order.currency) {
        issues.push("listing_currency_mismatch");
      }
      // Fixed listings: order price must be the listing's
      // price for that direction. Floating listings move
      // with the reference rate, so the stored snapshot
      // cannot verify the locked price — skip those.
      if (listing.pricingMode === "floating" && price !== null) {
        // Hack test 2026-12-30: rules allow +-15% of the
        // snapshot; flag >3% deviation so Gary sees band-edge
        // orders before agent-confirm (warning is cap-exempt).
        const snap = num(
          order.direction === "sell"
            ? listing.buyPrice
            : listing.sellPrice
        );
        if (snap !== null && snap > 0 &&
            Math.abs(price - snap) / snap > 0.03) {
          issues.push("floating_price_deviation");
        }
      }
      if (listing.pricingMode !== "floating" && price !== null) {
        const listingPrice = num(
          order.direction === "sell"
            ? listing.buyPrice
            : listing.sellPrice
        );
        if (listingPrice !== null && listingPrice > 0 &&
            Math.abs(price - listingPrice) >
              Math.max(0.01, listingPrice * 0.001)) {
          issues.push("listing_price_mismatch");
        }
      }
      const min = num(listing.minAmount);
      const max = num(listing.maxAmount);
      if (amount !== null && amount > 0) {
        if ((min !== null && min > 0 && amount < min * 0.99) ||
            (max !== null && max > 0 && amount > max * 1.01)) {
          issues.push("amount_out_of_listing_range");
        }
      }
    }
  }

  // Money orders must name a real approved agent (or admin).
  // Account sellers are any signed-in user — no check.
  if (!isAccount && ctx.agentUser !== undefined) {
    if (ctx.agentUser === null) {
      issues.push("agent_not_found");
    } else if (
      ctx.agentUser.role !== "agent" &&
      ctx.agentUser.role !== "admin" &&
      !isAdminEmail(ctx.agentUser.email)
    ) {
      issues.push("agent_not_approved");
    }
  }

  return {ok: issues.length === 0, issues};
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
  LINK_CODE_TTL_MS,
  telegramMessageFor,
  telegramTargets,
  shouldRemoveTelegramLink,
  pingRecipients,
  boostRecipients,
  agentApplicationNotifyKind,
  notificationUrl,
  pingOnCooldown,
  latestPingMs,
  pingCooldownDecision,
  telegramChatDecision,
  linkOverwriteDecision,
  newOrderNotifyPlan,
  safeSenderName,
  PING_COOLDOWN_MS,
  ADMIN_EMAILS,
  isAdminEmail,
  constantTimeEqual,
  canSyncAccountListing,
  accountListingSyncTarget,
  CLAIM_STALE_MS,
  CLAIM_TTL_MS,
  claimDecision,
  NOTIFY_RATE_LIMITS,
  hourBucketFor,
  isOverRateLimit,
  validateOrderEconomics,
};
