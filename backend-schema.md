# TrustPay backend schema — Firestore

Prepared 2026-12-06. Companion to `firestore.rules` (same folder) and
to `backend-plan.md` (the brief) and `notifications-plan.md` (push).

Firebase project: **monaddailynews (Blaze plan, pay-as-you-go)** —
Gary's existing "MonadDailyNews" project, repurposed for TrustPay
on 2026-12-06 (old project trustpay-7a6e2, Spark, kept as backup).
Same free quotas as Spark (Firestore 50,000 reads/day, 20,000
writes/day, 1 GiB stored; FCM free, no cap; Cloud Functions 2M
invocations/month free) — Blaze bills only above them, and at launch
volume the expected bill is $0. This document covers the schema,
the rules, and the exact console steps to deploy them.

**What the backend does:** shared listings, shared escrow chat,
push tokens for FCM. **What it does NOT do:** move real money.
KPay has no public API. Money still moves exactly as Gary specified
— buyer sends to Gary's KPay, Gary confirms receipt in the chat,
tells the agent to send the foreign currency, then Gary pays the
agent back via KPay. The backend only records trade states and
sends alerts. **No KPay number is stored anywhere in Firestore.**
No secrets or server keys are stored anywhere in Firestore either.

---

## 1. Roles and the admin gate

`users/{uid}.role` — one of:

| Role | Meaning |
|---|---|
| `user` | Ordinary user. Can browse listings, place orders, chat on their own trades. Default for every new account. |
| `agent-pending` | Applied to be an agent, waiting for Gary's decision. Sees the user view only. |
| `agent` | Approved by Gary. Sees the Agent Dashboard, can create/edit/pause their own listings, sees incoming orders. One person can be both user and agent (like Binance P2P). |
| `admin` | Gary only. Sees the admin panel (applications, all orders, all chats). |

**Admin gate — the ONLY admin is Gary, by verified email:**
`kAdminEmail = arn0ld190487@gmail.com`. The rules check
`request.auth.token.email == 'arn0ld190487@gmail.com'` **and**
`email_verified == true` (re-audit: an unverified
email/password registration of that address must gain
nothing), so the admin must sign in with Google using that
exact account. A `users/{uid}.role` value of `'admin'` alone
grants nothing — the verified-email check is the gate.

**Role grants are admin-only.** The rules enforce this:
- On `users/{uid}` **create**, `role` may only be `'user'` or
  `'agent-pending'` (or omitted). A new account can never create
  itself as `'agent'` or `'admin'`.
- On `users/{uid}` **update**, a non-admin may not change `role`
  at all (`request.resource.data.role == resource.data.role`);
  only the admin's update may change it (approval sets
  `'agent-pending'` → `'agent'`).

---

## 2. Collections

All timestamps are Firestore `Timestamp` (client writes
`FieldValue.serverTimestamp()`). Money is integers of MMK unless
noted. Foreign amounts are `double` in the currency's own unit.

### 2.1 `users/{uid}`

One doc per signed-in account. `uid` is the Firebase Auth uid.

| Field | Type | Notes |
|---|---|---|
| `displayName` | string | Shown as the agent/user name in listings and chat. |
| `email` | string | Required on create. The auth account's email. |
| `phone` | string? | Optional. |
| `role` | string | `user` \| `agent-pending` \| `agent` \| `admin`. See §1. |
| `verified` | bool? | Admin-granted green mark (2026-12-21), default absent/false. Admin-only write; admin counts verified. Listings snapshot it as `agentVerified`/`sellerVerified`; admin toggle batch-syncs existing listings (≤100 each). |
| `createdAt` | timestamp | |
| `updatedAt` | timestamp | |

Rules: owner read/write only (admin reads all); role changes
admin-only (§1); admin-only delete.

### 2.2 `agentApplications/{uid}`

One doc per applicant. Doc id == applicant's Auth uid.

| Field | Type | Notes |
|---|---|---|
| `applicantId` | string | == doc id / applicant uid. |
| `name` | string | Applicant's name (application form field 1). |
| `contact` | string | Phone / Telegram (form field 2). |
| `currencies` | array<string> | Which currencies they trade (form field 3). Subset of `USD, THB, KRW, MYR, SGD`, at least one. Nothing about *how* they send foreign currency — Gary already decided that is the merchant's own business. |
| `status` | string | `pending` \| `approved` \| `rejected`. |
| `createdAt` | timestamp | |
| `decidedAt` | timestamp? | Set by the admin when approving/rejecting. |
| `decidedBy` | string? | Admin uid/email. |
| `note` | string? | Optional admin note (e.g. rejection reason). |

**Lifecycle:** anyone signed in creates their own application
(`status` must be `'pending'`). The applicant may edit details
while `pending` but may **never** change `status`. Only the admin
may move `status`, and only `pending -> approved` or
`pending -> rejected` (no other transition exists). Approval is
two writes done together by the admin panel: set the application
`status = 'approved'` **and** set `users/{uid}.role = 'agent'`.
Rejection sets `status = 'rejected'` (role stays as-is; the user
may re-apply by editing the application back to `pending` — the
app must handle that, the rules allow the applicant to update
while `pending` only, so a rejected application needs an admin
reset or a fresh application; see §6 open point).

Rules: applicant create/read/update own; admin read/update all;
admin-only delete.

### 2.3 `listings/{listingId}`

The shared Marketplace. Replaces the old per-browser
`ListingsStore` (localStorage) — **no listings migrate**: the
backend starts with an empty shared marketplace; only approved
agents post. Gary deletes his "aung" test listing himself (it was
local-only and is gone with the old store).

Mirrors the Dart `Listing` model in `lib/data.dart`, plus the
fields the backend needs (`agentId`, `active`, `updatedAt`).
**The Dart model must gain `agentId` and `active` when the
backend build lands** — the rules require them on every write.

One listing covers **both** directions (no side): the agent both
buys and sells the currency. The user picks Buy or Sell on the
Marketplace.

| Field | Type | Notes |
|---|---|---|
| `id` | string | == doc id. |
| `agentId` | string | Owner's Auth uid. **Immutable** after create. |
| `agentName` | string | Display name (from `Listing.agentName`). |
| `currency` | string | `USD` \| `THB` \| `KRW` \| `MYR` \| `SGD`. |
| `sellPrice` | number | Agent's price at which they SELL foreign currency — what a user BUYING pays per unit. `> 0`. |
| `buyPrice` | number | Agent's price at which they BUY foreign currency — what a user SELLING gets per unit. `> 0`. |
| `minAmount` | number | Minimum order, foreign currency. `> 0`. |
| `maxAmount` | number | Maximum order, foreign currency. `>= minAmount`. |
| `active` | boolean | `true` = visible on the public Marketplace; `false` = paused (agent dashboard only). |
| `createdAt` | timestamp | **Immutable** after create. |
| `updatedAt` | timestamp | |

**Price units are the same as the rate card:** USD = MMK per $1;
THB = baht per 100,000 MMK; KRW/MYR/SGD = MMK per 1 unit. The
agent types both prices directly; either may be above TrustPay's
reference rate — **there is no margin limit**, the reference rate
is a guide only. Prices are stored as-is and used directly.

Rules: anyone (including signed-out visitors) may read listings
where `active == true`. An agent may also read their own listings
(paused or active) for the dashboard; the admin reads all. Writes
(create/update/delete) only by an approved agent — or the admin —
on their **own** listings (`agentId == uid`). The admin is treated
exactly like an agent for listings: he may post/edit/pause his own
listings, but has NO blanket edit/delete over other agents'
listings. `agentId`/`createdAt` immutable; prices/amounts
validated `> 0`, `maxAmount >= minAmount`.

**Client query rule (important):** Firestore list queries must
carry a filter the rules can prove, or they are rejected. Public
Marketplace queries must use `where('active', isEqualTo: true)`.
Agent dashboard queries must use `where('agentId', isEqualTo:
<own uid>)`. A query with neither filter fails.

### 2.4 `orders/{orderId}`

One doc per confirmed order. Created when the user confirms the
order card on the Marketplace. The Dart `Order` in `lib/data.dart`
is currently an in-memory computation only — the backend stores
its **money snapshot** so totals are fixed at order time and the
reference rate can never move them.

| Field | Type | Notes |
|---|---|---|
| `id` | string | == doc id. |
| `listingId` | string | The listing this order is against. |
| `agentId` | string | Agent on the trade. Must differ from `buyerId` (no self-trades). |
| `buyerId` | string | Buyer (order placer). == creator's uid. |
| `agentName` | string | Denormalised for display in the order list. |
| `currency` | string | `USD` \| `THB` \| `KRW` \| `MYR` \| `SGD`. |
| `direction` | string | `'buy'` \| `'sell'` — from the **user's** perspective. |
| `price` | number | The agent's stored price for this direction, snapshotted: `sellPrice` for Buy, `buyPrice` for Sell. `> 0`. |
| `amount` | number | Foreign currency amount. Sell: typed by the user. Buy: derived from `payMmk`. `> 0`. |
| `payMmk` | int? | **Buy only:** MMK the user pays. |
| `exchangeMmk` | int | MMK actually exchanged. Buy: `payMmk / 1.01` (fee stripped out). Sell: `amount × rate`. `>= 0`. |
| `feeMmk` | int | TrustPay's **1% escrow fee** on the exchange value. Buy: `payMmk − exchangeMmk` (so pay = exchange + fee exactly). Sell: 1% of the base value. `>= 0`. |
| `totalMmk` | int | Buy: the pay itself (`payMmk`). Sell: base − fee (what the user receives). `>= 0`. |
| `status` | string | See lifecycle below. Starts `'pending_agent'`. |
| `createdAt` | timestamp | |
| `updatedAt` | timestamp | |

**Fee model (UNCHANGED):** fee = 1% of exchange value. Buy takes
MMK (`payMmk`), Sell takes a foreign amount. Do not redesign
pricing — the math above is exactly `Order` in `lib/data.dart`
(`exchangeMmk`, `feeMmkValue`, `totalMmkValue`).

**Order lifecycle (`status`):**

| Status | Meaning | Who moves TO it |
|---|---|---|
| `pending_agent` | Waiting agent/seller price confirm; buyer must NOT pay yet. | (initial, buyer creates) |
| `pending_payment` | Price confirmed, buyer has not paid yet. | agent/seller ONLY (Gary 2026-12-18), from `pending_agent` |
| `paid` | Buyer sent MMK to Gary's KPay. | buyer, from `pending_payment` |
| `confirmed` | Gary confirmed receipt, told the agent to send. | admin, from `paid` |
| `agent_sent` | Agent sent the foreign currency / delivered the account. | agent, from `confirmed` |
| `completed` | Buyer confirmed receipt, escrow released. | buyer, from `agent_sent`; admin Close from any open status (for accounts = explicit **sold**); or admin resolving a dispute |
| `disputed` | A participant opened a dispute. | buyer, agent, or admin, ONLY from `paid`/`confirmed`/`agent_sent` (pre-payment dispute denied — dispute freeze, re-audit) |
| `cancelled` | Trade called off / agent rejected / order window expired (money 30 min / account 2 hours). | agent/seller reject ONLY (from `pending_agent`; admin uses Close); ANY participant/admin from an expirable status (`pending_agent`/`pending_payment` ONLY — step buttons, Gary 2026-12-19) once the window passes — money `createdAt` + 30 min, account + 2 hours; `paid` onward (`paid`/`confirmed`/`agent_sent`/`disputed`) NEVER auto-cancel, admin close only (`cancelReason: 'expired'`); buyer (from `pending_payment`), admin (from `paid`/`confirmed`/dispute) |
| `refunded` | Admin returned the buyer's money. | admin, from `disputed` (account listing returns to `active`, same as disputed → `cancelled`) |

`completed`, `cancelled`, `refunded` are **terminal** — no further
transition exists. Every other transition is listed in the table;
anything not listed is rejected by the rules.

Rules: readable by the buyer, the agent, and the admin only.
Creatable by a signed-in buyer (`buyerId == uid`) with a complete
valid money snapshot. **Updates are status-only**: the rules allow
changing `status` + `updatedAt` (+ `cancelReason`:
`'rejected'`/`'expired'`) and nothing else — no participant
may rewrite `buyerId`, `agentId`, amounts, or prices after the
order exists. Orders are **never deleted** (cancel instead).

### 2.5 `chats/{orderId}/messages/{messageId}`

The shared escrow chat. Chat doc id **== order id**. Messages are
a subcollection under it. The chat has exactly 3 participants:
**You (buyer) / Agent / Admin Gary** — the same 3-way model as the
current `escrow_screen.dart`. The admin line shown in the UI,
"Admin Gary will send the KPay number in this chat", stays a UI
string; **no KPay number is stored in any message or field**.

| Field | Type | Notes |
|---|---|---|
| `senderId` | string | == writer's Auth uid. Must equal `request.auth.uid`. |
| `senderRole` | string | `'buyer'` \| `'agent'` \| `'admin'` — the sender's role **in this trade** (buyer = placed the order, agent = agent on the order, admin = Gary). Must match the caller's actual role in the trade. |
| `senderName` | string | Display name. |
| `text` | string | 1–2000 characters. |
| `isSystem` | boolean? | `true` for system lines (order summary, admin notice). Optional; default `false`. |
| `createdAt` | timestamp | Order by this ascending. |

Rules: readable/writable only by the trade's participants —
validated against the parent order's `buyerId`/`agentId`
(`get()` on `orders/{orderId}`), plus the admin. Messages are
**immutable**: no update, no delete, except admin delete for
moderation.

### 2.6 `pings/{pingId}`

Chat bell ping (Gary 2026-12-19): a participant taps the bell in
the escrow chat; the client writes `{orderId, senderId,
createdAt, expiresAt}` (`expiresAt` = now + ~30 days,
rules-bounded 7–35 days, for Firestore TTL) and the
`notifyPing` Cloud Function sends FCM + Telegram to the OTHER
participants ("Please check the order chat"), 5-minute
cooldown per order + sender (client + function; function reads
the latest claim via an ordered query — composite index
`notificationEvents(senderId, type, orderId, createdAt DESC)`,
see SECURITY.md). Rules: create/read only by the order's
participants/admin, `senderId == uid`, immutable.

### 2.7 `fcmTokens/{uid}`

Push tokens for Firebase Cloud Messaging (web push first — see
`notifications-plan.md`). One doc per user; doc id == uid.
A user may hold one current token per platform; the app
overwrites its own doc when the token refreshes.

| Field | Type | Notes |
|---|---|---|
| `token` | string | FCM registration token. Non-empty. |
| `platform` | string | `'web'` \| `'android'` \| `'ios'`. |
| `updatedAt` | timestamp | |

Rules: only the owner reads/writes their own token (length
capped at 512); functions use the Admin SDK. Nobody else —
admin client included — may read them.

---

## 3. Indexes

Firestore needs these composite indexes; without them the queries
fail at runtime with a "requires an index" error (the error itself
contains a console link that creates the exact index — see §4.3).

| # | Collection | Fields | Used by |
|---|---|---|---|
| 1 | `listings` | `currency` ASC, `active` ASC, `createdAt` DESC | UNUSED since 2026-12-06 (see note below). Harmless to leave in the console; delete it only if tidying indexes. |
| 2 | `orders` | `buyerId` ASC, `createdAt` DESC | "My orders" list for the buyer. |
| 3 | `orders` | `agentId` ASC, `createdAt` DESC | Incoming orders in the Agent Dashboard. |
| 4 | `agentApplications` | `status` ASC, `createdAt` DESC | Admin panel queue (pending applications first/oldest). |
| 5 | `chats/{orderId}/messages` | `createdAt` ASC | Chat history, oldest first. Single-field — Firestore creates single-field indexes automatically, so this one normally needs no manual step; listed here so a failure is recognised, not a mystery. |

Note (2026-12-06 — the My Listings bug): the listings queries
use NO orderBy and NO composite index. The public Marketplace
query is a single filter (`active == true`, currency is filtered
in memory by the screen) and the dashboard's own-listings query
is a single filter (`agentId == uid`); both are served by the
automatic single-field indexes, and newest-first order is
applied in memory in `ListingsService`. Index 1 above
(`currency`, `active`, `createdAt`) does NOT serve either query
— a composite index only matches when the query constrains its
leading fields, and neither query constrains `currency`. The
old note claiming index 1 "also serves" the dashboard query was
wrong: the dashboard query (`agentId` + `createdAt` orderBy)
needed an (agentId, createdAt) index that never existed, so
Firestore rejected it on every view and the dashboard showed
"Something went wrong". The code-only fix (drop orderBy, sort
in memory) removes the need for any listings composite index.
A second defect compounded it: try/catch around `yield*` does
NOT catch stream errors in Dart (verified by a probe test), so
the old "degrade to empty list" catch never fired and the error
reached the UI. The listings streams now use await-for +
try/catch, which does catch stream errors. The same
yield* + try/catch pattern still exists in the orders, chat
and applications services — their indexes exist, so they do
not fail today, but their degrade-to-empty safety net is
equally dead; harden them the same way if they are ever touched.

---

## 4. Deploying the rules — exact console steps

Do this **after** the Firebase project exists and Firestore is
enabled in it (the browser task creating the project does that;
see §5 for which steps only Gary can do).

### 4.1 Open the Rules editor

1. Go to https://console.firebase.google.com
2. Open the TrustPay project.
3. Left menu → **Build → Firestore Database**.
4. Top tabs → **Rules**.

### 4.2 Publish `firestore.rules`

1. Open `~/workspace/trustpay/firestore.rules` in this repo and
   copy the entire file.
2. In the Rules editor, select all existing text and paste the
   file contents over it.
3. Click **Publish**. The console validates the syntax before
   publishing — if it reports an error, do **not** publish; fix
   the file in the repo first, then paste again. (The rules have
   **not** been syntax-checked anywhere yet — there is no Firebase
   CLI/emulator on this machine — so the console's validation on
   first publish is the first real check. See §6.)
4. Confirm the "Rules published" notice and the publish timestamp.

### 4.3 Create the composite indexes

Two ways; both end in the same place.

**Way A — from the error link (easiest, recommended).** The first
time the app runs a query that needs a missing index, Firestore
returns an error containing a console URL. Open that URL while
signed in to the project — the index form opens pre-filled with
the exact collection and fields — click **Create**. Repeat for
each query (listings, buyer orders, agent orders, applications).

**Way B — manual.** Firestore Database → **Indexes** tab →
**Add index**:
- Collection ID `listings`; fields `currency` Ascending,
  `active` Ascending, `createdAt` Descending; Query scope
  **Collection**. Save.
- Collection ID `orders`; fields `buyerId` Ascending,
  `createdAt` Descending. Save.
- Collection ID `orders`; fields `agentId` Ascending,
  `createdAt` Descending. Save.
- Collection ID `agentApplications`; fields `status`
  Ascending, `createdAt` Descending. Save.
- Messages need no manual index (single-field, automatic).

Index builds take a few minutes; status shows **Building** then
**Enabled**. Queries using an index fail until it is Enabled.

### 4.4 Smoke-test after publishing (in the app, once the backend build lands)

1. Signed out: Marketplace shows active listings; opening a
   listing's order card as a signed-out user must fail.
2. Signed in as a normal user: can place an order; can read only
   their own orders; cannot create a listing (rules deny —
   role is `user`, not `agent`).
3. Apply as agent → application appears in the admin panel;
   approve as Gary → role becomes `agent`, dashboard appears.
4. Agent creates a listing → visible to everyone; pause it
   (`active = false`) → disappears from public Marketplace,
   still visible in the dashboard.
5. Full trade: buyer pays (status `paid`) → Gary confirms →
   agent marks sent → buyer confirms → `completed`. Try an
   illegal jump (e.g. buyer marking `confirmed` directly) — it
   must be rejected.
6. Chat: all three participants see the same messages; a fourth
   user cannot read the chat.

---

## 5. What only Gary can do (he owns the Google account)

- **Use the Firebase project** on his Google account
  (monaddailynews, Blaze plan — moved from trustpay-7a6e2 on
  2026-12-06) with Firestore + Google sign-in enabled.
  Nobody else can do this for him — the project lives under his
  account.
- **Sign in as the admin**: the admin gate is his email
  (`arn0ld190487@gmail.com` — his Firebase project owner account,
  NOT heinlaylay5454@gmail.com which is only his Vercel email), so he must sign in to the app /
  console with Google using that exact account.
- **Provide the `firebaseConfig` + VAPID key** to the build
  (Phase 2 of the backend build) — through a secure method, never
  in chat. These go into the app's Firebase initialisation and
  web-push setup; they are not in this repo and not in these
  rules.
- **Approve / reject agent applications** in the admin panel
  (only he sees it) and confirm KPay receipts in escrow chat —
  that is his job as the central escrow holder, not something
  the rules can do.
- Publishing rules and creating indexes (§4) can be done by
  anyone with Editor/Owner access to the Firebase project, but
  in practice that is Gary unless he adds someone.

## 6. Open points / things NOT verified

- **Rules syntax is NOT validated.** There is no Firebase CLI
  and no Firestore emulator on this machine (no `firebase`
  binary, no Java), so `firestore.rules` has not been compiled
  anywhere. The Firebase console's validation on first publish
  (§4.2 step 3) is the first real syntax check — expect to fix
  small issues there if it complains. Functions used were kept
  to the documented set only (`request.auth`, `get()`,
  `resource.data`, `request.resource.data.diff().affectedKeys()
  .hasOnly()`, `in`, `is string/number/int/bool/list/timestamp`,
  `size()`), so the risk is low but not zero.
- **Rejected applications cannot be re-applied to by the
  applicant alone**: the rules let an applicant update only
  while `status == 'pending'`, so a `rejected` application is
  stuck unless the admin resets it to `pending` or the app
  lets the user file a fresh application (new doc write is a
  create, which the rules allow only if the doc doesn't exist
  — a second create on the same `{uid}` doc id would be an
  update). Decide in the app build: either the admin panel gets
  a "reopen" action (admin update `rejected -> pending`), or
  re-application is a new `agentApplications/{uid}` write the
  admin must enable. Do not silently let applicants flip their
  own status.
- **Dart model gaps**: `Listing` in `lib/data.dart` has no
  `agentId` / `active` fields and `createdAt` is an ISO string
  locally vs a Firestore `Timestamp`; `Order` is in-memory only
  with no `id`/`status`/snapshot fields. The backend build
  (Phase 1) must add these — the rules require them on write.
- **Order money validation is structural, not arithmetic**: the
  rules check the money fields exist, are integers `>= 0`, and
  the status flow — they do **not** recompute
  `feeMmk == 1% of exchangeMmk` or `totalMmk` from the price.
  A malicious client could write wrong money figures into its
  own order. The escrow flow limits the damage (Gary confirms
  real KPay receipt before telling the agent to send, and the
  chat is the record), but if exact money integrity is ever
  required it needs a Cloud Function, not rules. Flagged, not
  solved here — Gary's confirmation step is the control.
- **FCM sending is not covered here**: these rules only store
  tokens. Actually sending a push on a status change needs a
  Cloud Function (Blaze plan) or a manual send from the console
  — per `notifications-plan.md` the PWA launch uses free
  Firebase web push; the send mechanism is a Phase-2/3 build
  decision, not part of this schema.
- **No migration of old listings**: confirmed by Gary's
  decision — the old store was per-browser, so there is nothing
  shared to carry over. The backend starts empty.

---

## 7. Security hardening (added 2026-12-20, from the 2026-12-19 audit)

Owner checklist with exact steps: `SECURITY.md` (same folder). This
section records only the backend-schema consequences. Audit:
`~/workspace/your_files/trustpay-security-audit.md`. Verdict at audit
time: not ready for unrestricted public launch with real money until
Critical 1–4 are fixed; soft launch with known merchants only, Gary
manually verifying every order total.

- **Live rules ≠ repo rules (C1).** Deployed Firestore rules are an
  older variant plus minimal clauses; §2's rules summaries describe
  the repo `firestore.rules`, not guaranteed live behaviour. Fix:
  back up deployed rules, diff, add emulator rules tests
  (`@firebase/rules-unit-testing`, all roles/transitions), publish
  the full repo ruleset once, smoke-test buyer/agent/admin. After
  that, rules change only via repo + tests + full publish — no more
  minimal console clauses. Plan: `SECURITY.md` §7.
- **Schema fields the fixes add** (not yet in §2 tables):
  `notificationEvents/{id}.expiresAt` (created + 30d) and
  `orderFlags/{id}.expiresAt` (created + 180d, function-written
  suspicious-order flags, admin-read-only in rules) for Firestore
  TTL policies; TTL on `telegramLinkCodes.expiresAt`;
  `reports/{id}` (listing reports, audit M3: reporter creates,
  admin reads, immutable) and `pings/{id}` carry no expiry field
  yet — adding one needs rules + client together. TTL must point
  at `expiresAt`, never `createdAt` (would delete within ~24h).
  Steps: `SECURITY.md` §6.
- **Order/chat validation moves into rules** (C2/C3/C4/H1/H4):
  order-create verifies listing ownership/active/currency, price vs
  listing or floating bounds, min/max, and 1% fee/total arithmetic;
  account reserve stamps reservedBy/reservedAt and seller edits lock
  while reserved; chat `isSystem` is server-only, `senderName`
  capped, no extra fields; all `createdAt == request.time`; user
  email bound to the auth token. Until these land, §2/§6's
  "structural, not arithmetic" warning still applies.
- **Secrets.** Telegram bot token was exposed in chat 2026-12-16;
  rotation via BotFather `/revoke` + `TELEGRAM_BOT_TOKEN` secret
  update + by-name redeploy of the five asia-southeast1 functions +
  `setWebhook` with `TELEGRAM_WEBHOOK_SECRET` is pending Gary's
  go-ahead (`SECURITY.md` §1). No secret values in repo, docs, or
  chat. Admin Google account 2FA/hardware key: `SECURITY.md` §2.
  Functions should resolve admin recipients by admin email only, not
  `role == 'admin'` docs (H5).
- **Web headers.** `vercel.json` (headers-only; dashboard build
  settings untouched) adds frame denial, nosniff, referrer and
  permissions policies, COOP `same-origin-allow-popups` (plain
  `same-origin` would break Google sign-in popup), HSTS, and a CSP
  in **report-only** mode first — flip to enforcing after Gary's
  phone test (`SECURITY.md` §8 lists every origin and why).
- **apiKey / App Check / budget.** Restrict the public web apiKey by
  HTTP referrer (`trustpay-ashen.vercel.app/*`,
  `monaddailynews.firebaseapp.com/*`); App Check (reCAPTCHA) in
  monitor mode first, enforce per-product at ≥99% verified, adding
  reCAPTCHA origins to the CSP before enforcing; budget is currently
  alerts-only (฿150/month) — quota caps preferred over programmatic
  billing disable, which would take the app offline. Steps:
  `SECURITY.md` §3–§5.
- **Rates trust.** App fetches unsigned `rates.json` from the public
  `rates` branch (single scraped source + free cross API). The
  5%/hour damping clamp is in `.github/scripts/fetch-rates.py`
  (repo commit `6444bf0`); confirm pushed/live before relying on it.
  Agent-confirm + floating bounds/auto-pause are the live mitigations
  (`SECURITY.md` §11).
- **Privacy/retention undecided** (M8): completed-chat retention,
  account deletion/export flow, in-app EN/Myanmar privacy notice,
  account-image tracking. Gary decides; see `SECURITY.md` §9.
  Dependency pins and the unpinned Flutter-stable Vercel build:
  `SECURITY.md` §10.

## 8. Re-audit residuals (2026-12-20) — authoritative additions

Where §2/§6/§7 disagree with this section, this section wins.
Deploy order (functions → rules → client) and rollback:
`SECURITY.md` "Re-audit residuals". Nothing here is live until
that deploy runs.

### 8.1 `reserveAccountOrder` — the only account-reserve path

HTTPS function, asia-southeast1, Node 22. Rules deny direct
client account-order create and any client move of an account
listing to `reserved`.

- Request: `POST {listingId, requestId, expectedPriceMmk}`,
  `Authorization: Bearer <Firebase ID token>`. CORS:
  `https://trustpay-ashen.vercel.app` + localhost/127.0.0.1 dev.
- Success: `200 {orderId}`. Errors: `{error}` with 400 (bad
  body/requestId), 401 (missing/invalid token), 403 (unverified
  email, no `users/{uid}` doc, own listing), 404 (listing not
  found), 409 (listing not active/malformed, requestId reused
  for a different listing, `expectedPriceMmk` != current
  `priceMmk` — re-audit2 price pin, seller changed the price
  since the buyer viewed it), 429 (caps below), 500 (retry).
  `expectedPriceMmk` is optional only for old clients during
  the deploy window; new clients always send the viewed price.
- `requestId`: client idempotency key, 16–128 chars
  `[A-Za-z0-9_-]` (UUID recommended). Order id =
  `acc_` + first 40 hex of sha256(`uid:requestId`). Retry with
  the same requestId+listing returns the same `orderId` (even
  if that order was cancelled — mint a fresh requestId for a
  fresh attempt); same requestId + different listing = 409.
- One transaction: verify buyer doc, count caps, build order
  from the listing (seller in `agentId` slot, `type:'account'`,
  title/category/platform snapshot, price=amount=exchange=
  `priceMmk`, fee = round(1%), total = exchange+fee,
  `status:'pending_agent'`, server timestamps), create order,
  stamp listing `status:'reserved'`, `reservedBy`,
  `reservedAt`, `reservedOrderId` (= order id).
- Caps: **5 open account orders per buyer** (open =
  pending_agent/pending_payment/paid/confirmed/agent_sent/
  disputed; queried directly by buyerId + type + open
  status-in, limit = cap, so order-history size cannot bypass
  it — re-audit2) and **20 attempts per buyer per
  clock hour** in `reserveAttempts/{uid}` `{hourBucket, count,
  updatedAt, expiresAt}` (function-only collection, rules
  default-deny; idempotent retries don't count, failed attempts
  do).

### 8.2 Account listing sync + legacy reservations

`notifyOrderStatus` flips a listing only on terminal account
orders — completed → `sold`, cancelled/refunded → `active`,
disputed/non-terminal → no flip — and only when
`listing.sellerId == order.agentId`,
`listing.reservedBy == order.buyerId` and
`listing.reservedOrderId == orderId` (all present). Sync clears
all three stamps. Legacy reservations without
`reservedOrderId` never auto-flip: blocked, flagged
`listing_sync_blocked`, Gary releases/marks sold manually
(admin rules clause: status active/sold + stamp-clearing only).
Seller/admin clients may clear stamps (`FieldValue.delete()`,
not null) or leave them unchanged; setting a stamp value is
denied for everyone.

### 8.3 Reports, order flags, support messages, TTL fields

- `reports/{id}` create (reporter): `{reporterId, listingId,
  reason, createdAt, status:'open' (optional; missing = open),
  expiresAt}` with
  `expiresAt` in (now+7d, now+35d), client writes now+30d.
  Admin read; admin-only update of `status`
  (`open|resolved`), `resolvedAt` (server time), `resolvedBy`
  (admin uid), `updatedAt`. No client create-resolved, no
  delete. Legacy reports without `status` read as open.
- `supportMessages/{id}` create (signed-in owner): `{userId,
  userName, userEmail (= token email), category
  (general|order|payment|account|agent|other), message
  (3-2000 chars), status:'open', createdAt (server),
  expiresAt}` with `expiresAt` in (now+90d, now+200d), client
  writes now+180d. Owner/admin read only (never public);
  admin-only update of `status` (`open|resolved`),
  `resolvedAt`, `resolvedBy`, `updatedAt`. No delete.
  `notifySupportMessage` alerts admin (FCM+Telegram, 10/hr
  per sender cap).
- `orderFlags/{orderId}`: function-written (incl.
  `acknowledged:false` on every fresh flag, `expiresAt`
  +180d). Admin read; admin-only update of `acknowledged`
  (bool), `acknowledgedAt`, `acknowledgedBy`, `updatedAt`.
  No client create/delete; issues/totals immutable.
- `pings/{id}.expiresAt` as §2.6. TTL policies to enable in
  console: `notificationEvents.expiresAt`,
  `orderFlags.expiresAt`, `telegramLinkCodes.expiresAt`,
  `pings.expiresAt`, `reports.expiresAt`,
  `supportMessages.expiresAt`,
  `reserveAttempts.expiresAt` (SECURITY.md §6).
- Index to create: `notificationEvents` (`senderId` Asc,
  `type` Asc, `orderId` Asc, `createdAt` Desc) for the ping
  cooldown ordered query; bounded unordered fallback until
  Enabled.

### 8.4 Boost Admin chat (Gary 2026-12-28)

- `boostChats/{uid}` — one persistent thread per signed-in
  user: `{userId, userName, userEmail (= token email),
  userRole, lastMessageId, lastMessageText, lastSenderId,
  lastSenderRole ('user'|'admin'), lastMessageAt,
  userUnreadCount, adminUnreadCount, createdAt, updatedAt}`.
- `boostChats/{uid}/messages/{messageId}`:
  `{senderId, senderRole, senderName, text (1-2000 chars),
  createdAt (server)}`. Immutable, no delete.
- Thread + message are written in ONE transaction; rules bind
  them with `getAfter`/`existsAfter` (summary must point at a
  real post-write message with matching sender/text/time), so
  neither half can be forged alone and unread counters move
  exactly (+1 capped 9999 for the other side, 0 for the
  sender). Mark-read updates only the caller's own counter.
- Owner/admin read only. Only the owner creates their thread;
  admin replies to existing threads (admin's own thread is
  allowed, counters stay 0). No impersonation: senderRole is
  derived from the admin-email gate, admin senderName is the
  literal `Admin`, user name must be their own screened name.
- `notifyBoostMessage` (asia-southeast1) alerts the other
  side FCM + Telegram, 30/hr per sender notification cap,
  deep link `/#/boost-chat?uid=<thread uid>`. Admin list is
  capped at the 100 newest threads; chat shows latest 200.
- No Boost price/payment state exists in the data model —
  price and payment are agreed in the chat; admin turns Boost
  on manually. Residual: direct-API message flooding cannot
  be fully stopped by rules (one thread per user, 2000-char
  cap, notification cap; App Check deferred by Gary).
