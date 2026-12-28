# TrustPay security — owner checklist

Written 2026-12-20 from the 2026-12-19 security audit
(`~/workspace/your_files/trustpay-security-audit.md`). This file is the
plain-steps version for Gary. **No secret values belong in this file,
in chat, or in the repo — ever.** Where a step needs a secret, it goes
through the secure capture / Secret Manager route only.

Who does what: Gary does the account steps only he can do (BotFather,
Google account, console approvals). Muse does code, deploys and
verification. Gary never needs a laptop, git, or the Firebase CLI.

## Do-first order (before unrestricted public launch)

1. Rotate the Telegram bot token (§1) — it was exposed in chat.
2. Lock down the admin Google account (§2) — it is the whole platform.
3. Publish the full Firestore rules + emulator tests (§7) — live rules
   currently differ from the repo rules (audit Critical 1).
4. Restrict the Firebase apiKey by referrer (§3).
5. Turn the CSP from report-only to enforcing after the phone test (§8).
6. App Check in monitor mode (§4), budget hard actions (§5), TTL
   policies (§6), then the decision items (§9–§11).

Until Critical 1–4 from the audit are fixed, soft launch with known
merchants only, and Gary manually verifies every order total in chat.

---

## Re-audit residuals (2026-12-20) — code done, deploy in THIS order

Backend + client fixes for every code-fixable residual in
`~/workspace/your_files/trustpay-security-reaudit-my.md`. **Nothing
in this section is live until the deploy below runs.** What changed:

- **Dispute freeze closed:** dispute only from
  `paid`/`confirmed`/`agent_sent` (rules). Admin resolves
  disputed → completed (account listing **sold**) / cancelled /
  refunded (listing **back to active**). Generic admin Close to
  completed is the explicit sold choice — never use it when a
  refund is owed. Disputed orders flip no listing while frozen.
- **Bare reserve closed:** account orders are created ONLY by the
  new `reserveAccountOrder` HTTPS function (asia-southeast1,
  Node 22). Rules deny direct client account-order create and any
  client move to `reserved`. The function verifies the Firebase
  ID token (verified email required, user doc must exist, not own
  listing), builds the order from the listing server-side
  (1% fee, `pending_agent`), and stamps
  `reservedBy`/`reservedAt`/`reservedOrderId` atomically.
  Interface: `POST {listingId, requestId}` +
  `Authorization: Bearer <ID token>` → `200 {orderId}`, errors
  `{error}` 400/401/403/404/409/429. `requestId` (16–128 chars)
  is the idempotency key: retry returns the same `orderId`,
  reuse for a different listing is 409, retrying a cancelled
  order's requestId returns that cancelled order (mint a fresh
  requestId for a fresh attempt). Caps: **5 open account orders
  per buyer**, **20 reserve attempts per buyer per clock hour**
  (`reserveAttempts/{uid}`, function-only). CORS:
  `https://trustpay-ashen.vercel.app` + localhost dev only.
- **`reservedOrderId` binding everywhere:** the status function
  flips a listing only when seller, `reservedBy` **and**
  `reservedOrderId` all match that exact order. **Legacy
  reservations without `reservedOrderId` never auto-flip** —
  they are flagged (`listing_sync_blocked`) and Gary releases
  (→ active) or marks sold manually in the app after checking
  the trade. Seller/admin clients can clear reserve stamps,
  never forge them.
- **Admin gate:** rules `isAdmin()` now also requires
  `email_verified == true`. Console check (Gary/Muse, 1 minute):
  Firebase console → Authentication → Sign-in method — confirm
  only Google is enabled; if Email/Password is on and unused,
  disable it.
- **Telegram:** linking is private-chat only (group redemption
  rejected, code not consumed) and a link is never silently
  moved to a different chat — disconnect in Profile first, then
  reconnect. **Token rotation (§1) is still Gary's open step.**
- **Ping cooldown:** ordered query (`createdAt` desc, limit 5).
  Create the composite index **before or with** the functions
  deploy: Firestore → Indexes → Add index, collection
  `notificationEvents`, fields `senderId` Asc, `type` Asc,
  `orderId` Asc, `createdAt` Desc, scope Collection. Until it is
  Enabled the function falls back to a bounded unordered read
  (cooldown still applied, just less airtight) and logs a warning.
- **Notification senderName screened:** only an admin sender is
  ever labelled "Admin Gary" in push/Telegram; reserved-looking
  stored names become Buyer/Agent labels.
- **Suspicious-order admin warning** is exempt from the
  notification rate cap (admin copy always sent).
- **FCM token length cap** 512 in rules.
- **TTL fields:** `pings`/`reports` now carry `expiresAt`
  (~30 days, rules-bounded) — add TTL policies for them (§6).
  `reserveAttempts.expiresAt` (+48h) too.
- **Admin queues:** `reports.status` `open|resolved`
  (missing on create/legacy = open) +
  `resolvedAt`/`resolvedBy`; `orderFlags.acknowledged` (bool) +
  `acknowledgedAt`/`acknowledgedBy`. Admin update only; no
  client create/delete. A fresh flag resets `acknowledged`.

### Deploy order — CRITICAL, do not reorder

Quiet time, all three steps back-to-back, Gary phone ready:

1. **Functions first, by name only** (never blanket; the five
   pre-existing us-central1 v1 functions must not be touched):
   `firebase deploy --only functions:notifyNewOrder,functions:notifyNewMessage,functions:notifyOrderStatus,functions:notifyPing,functions:telegramWebhook,functions:reserveAccountOrder --project monaddailynews`
   Confirm all six ACTIVE, asia-southeast1, Node 22. Create the
   ping composite index above (can be done any time before).
   The old client still works against the new functions.
2. **Rules second:** publish the full repo `firestore.rules`
   (back up the currently deployed rules first, §7 step 1).
   From this moment the OLD client cannot reserve accounts,
   ping, or report (new required fields / function-only
   reserve) — that window is why step 3 follows immediately.
   Money orders, chat and sign-in are unaffected.
3. **Client third:** deploy the client that calls
   `reserveAccountOrder` and writes `expiresAt`/`status`.
   Then Gary phone-tests: account reserve end-to-end (buy →
   seller confirm → paid → dispute denied before paid, allowed
   after → admin resolve refunded → listing active again; and
   a completed account order → listing sold), ping, report,
   Telegram private link + group rejection, money order.

**Rollback:** rules are the risky step — re-publish the backed-up
rules to restore old-client behaviour instantly (the new function
keeps working; direct reserve becomes possible again, so treat
rollback as temporary). Functions roll back by redeploying the
previous code by name; do NOT delete `reserveAccountOrder` while
the new client is live or account buying breaks. Client rolls
back via Vercel's previous deployment. If only the client is
rolled back, also roll rules back, or reserve/ping/report stay
broken for the old client.

**Still not code-fixable / still open after this:** bot-token
rotation and admin 2FA (Gary, §1–§2), App Check (§4, monitor
first), TTL policy switches (§6), CSP enforcing flip (§8),
`functions/package-lock.json` could not be generated offline
(npm cache had no registry metadata — generate it on a machine
with network, without changing dependency versions, and commit
it), money-order floating ±15% band (agent-confirm is the
control), write rate limits beyond reserve/ping/notification
caps, rates single-source (§11). No system is ever "100%
secure" — soft launch with known merchants until Gary's phone
tests above pass, then decide on public launch.

## 1. Rotate the Telegram bot token (audit H2)

The current token was sent in chat on 2026-12-16 and Gary authorised
using it temporarily. Anyone holding it can send fake TrustPay alerts
with phishing links to linked users. Rotate before public launch.
Expected downtime: notifications pause for a few minutes between
revoke and redeploy. Do it at a quiet time, not mid-trade.

Gary's steps (phone, ~2 minutes):

1. Open Telegram → **@BotFather** → send `/mybots`.
2. Pick the TrustPay notifications bot → **API Token** → **Revoke
   current token**. The old token dies immediately.
3. BotFather shows the **new token**. Do NOT paste it in chat, do not
   screenshot it into chat. Hand it over only via the secure capture
   page Muse provides.

Muse's steps (after receiving the new token securely):

4. Update the secret (value never printed or logged):
   `firebase functions:secrets:set TELEGRAM_BOT_TOKEN --project monaddailynews`
5. Redeploy **by name only** (never a blanket deploy; the five
   pre-existing us-central1 v1 functions must not be touched):
   `firebase deploy --only functions:notifyNewOrder,functions:notifyNewMessage,functions:notifyOrderStatus,functions:notifyPing,functions:telegramWebhook,functions:reserveAccountOrder --project monaddailynews`
   (region asia-southeast1, Node 22 — confirm ACTIVE in console.)
6. Re-register the webhook with the existing webhook secret (the
   `TELEGRAM_WEBHOOK_SECRET` secret does not need rotating unless it
   was also exposed):
   `https://api.telegram.org/bot<NEW_TOKEN>/setWebhook?url=<telegramWebhook URL from Firebase console>&secret_token=<TELEGRAM_WEBHOOK_SECRET>&drop_pending_updates=true`
   Run this from a terminal that does not log the URL; never paste
   the filled-in URL anywhere.
7. Verify: `getWebhookInfo` shows the right URL and no errors; the
   **old** token now fails `getMe`; Gary taps Profile → Connect
   Telegram, links again if prompted, and a test order/ping arrives
   in Telegram with sound on his phone. Only then call it done.

Also fix while in there (code, audit H2): make link-code redemption a
Firestore transaction (currently get-then-set; one code could link two
chats if redeemed concurrently).

## 2. Admin Google account lockdown (audit H5)

One Google account is Firebase owner + admin + escrow holder. If it is
taken over, the whole platform and every chat/token go with it.

Gary's steps (the admin account named in `backend-schema.md` §1):

1. Go to myaccount.google.com → **Security** → **2-Step Verification**:
   turn it on if not already. Add an **authenticator app** and a
   **passkey or hardware security key** (a hardware key is the
   strongest; a phone passkey is a good free step).
2. **Backup codes**: generate them, print or write them down, store
   offline (not in phone photos, not in chat). Regenerate if ever
   shared.
3. Check **recovery email and recovery phone** are current and are
   Gary's own.
4. **Your devices**: sign out every session/device Gary does not
   recognise.
5. Turn on **Google security alerts** and review third-party access;
   remove anything unknown.
6. Consider Google's **Advanced Protection Program** only after
   checking it won't block the sign-in paths TrustPay/Firebase need —
   it restricts some app access. Decide deliberately, don't rush it.
7. Same treatment for the **GitHub account** (it controls the code and
   the public `rates` branch the app trusts) and the **Vercel
   account** (it controls deploys): 2FA/passkey on, recovery codes
   offline.

Code follow-up (Muse): Cloud Functions should resolve admin
notification recipients by the admin **email only**, not by any user
doc with `role == 'admin'` (audit H5).

## 3. Restrict the Firebase apiKey by HTTP referrer (audit M4)

The web `apiKey` in the app config is public by design — it is not a
secret. But unrestricted, anyone can use it from their own site
against Gary's project quota. Restrict it:

1. Google Cloud console → project **monaddailynews** → **APIs &
   Services → Credentials**.
2. Open the **browser/API key** the web app uses (the one in
   `lib/firebase_options.dart` / `web/firebase-messaging-sw.js` —
   identify it by name, don't copy the value anywhere).
3. **Application restrictions → HTTP referrers (web sites)** → add:
   - `trustpay-ashen.vercel.app/*`
   - `monaddailynews.firebaseapp.com/*` (Auth handler)
   - `localhost/*` only if local web testing is still needed; remove
     before public launch.
4. Save, wait a few minutes, then Gary phone-tests: Google sign-in,
   Marketplace load, placing a test order, Telegram connect. If
   sign-in breaks, re-check the referrer list before anything else.
5. Optional second step, only after step 4 passes: **API
   restrictions** — limit the key to just the APIs the app calls
   (Identity Toolkit, Secure Token, Cloud Firestore, Firebase
   Installations, FCM registration). This can break the app if an API
   is missed, so do it separately, test again, and be ready to revert.
6. If a custom domain is added later, add its referrer **before**
   pointing users at it.

## 4. App Check (audit H3)

App Check proves requests come from the real app, cutting scripted
abuse of Firestore/Auth/Functions. It needs a small code change (the
app does not send App Check tokens yet) — monitor first, enforce last.

1. Firebase console → **App Check** → register the **web app** with
   **reCAPTCHA Enterprise** (or reCAPTCHA v3). Note the site key; it
   goes into the app code (site keys are public, not secrets).
2. Muse wires `firebase_app_check` into the app and adds the
   reCAPTCHA origins (`https://www.google.com`,
   `https://www.gstatic.com`) to the CSP in `vercel.json` — without
   that, the CSP will block the challenge once enforcing.
3. Deploy and leave enforcement **OFF** (monitor mode) for at least a
   week of real use. Watch App Check metrics: verified vs unverified
   requests per product.
4. Enforce one product at a time (Firestore first, then Auth, then
   Functions) only when ≥99% of legitimate traffic shows verified.
   Enforcing early locks real users out — especially older phones and
   in-app WebViews, which is exactly TrustPay's arrival path.
5. Keep a rollback note: enforcement can be switched off in the same
   console screen in seconds if users report breakage.
6. Cost: reCAPTCHA Enterprise has a free monthly allowance far above
   current volume; confirm the quota in console so the $0 rule holds.

App Check complements, not replaces, per-user rate limits in rules/
functions (audit H3: order/message/ping throttles).

Boost Admin chat (2026-12-28) follows the same pattern: rules
bind thread+message atomically and cap text/counters, the
notify function caps alerts at 30/hr per sender, but direct-API
message flooding cannot be fully stopped without App Check —
one thread per user keeps the blast radius small.

## 5. Budget: from alerts-only to hard actions (audit H3)

Today there is a ฿150/month **alerts-only** budget — it emails, it
does not stop spend. Blaze has no built-in spending cap. Options, in
order of safety:

1. **Keep + tighten alerts**: Google Cloud console → **Billing →
   Budgets & alerts** → thresholds at 50% / 90% / 100% of a monthly
   amount Gary chooses, emailed to Gary. (Gary sets the number; Muse
   does not invent it.)
2. **Quota caps** (preferred hard limit): cap the things abuse would
   burn — Cloud Functions `maxInstances` (already capped), and review
   Firestore/Functions quotas in console. Quotas stop runaway cost
   without killing the project.
3. **Programmatic billing disable** (last resort): budget → Pub/Sub
   topic → a function that disables billing for the project at 100%.
   ⚠️ This takes TrustPay fully offline (Firestore/Auth/Functions
   stop) until Gary re-enables billing. Only add it with a threshold
   Gary explicitly approves, and test the alert path (not the kill
   path) first.
4. Weekly habit until launch: glance at Billing → Reports; any
   unexpected line item gets investigated the same day.

## 6. TTL policies — stop unbounded collections (audit M1)

`notificationEvents` and `pings` grow forever today. Firestore TTL
deletes docs automatically once a timestamp field passes — free, no
function needed. **Important:** TTL deletes when the chosen field's
time is in the past, so pointing TTL at `createdAt` would delete docs
within ~24h of creation. That is too aggressive to rely on for
dedupe/cooldown records. Do it properly:

1. Expiry fields as actually written by the integrated code:
   - `notificationEvents/{id}` → already writes `expiresAt`
     (created + 30 days). TTL policy on `expiresAt`.
   - `orderFlags/{id}` → already writes `expiresAt`
     (created + 180 days). TTL policy on `expiresAt`.
   - `telegramLinkCodes/{code}` → TTL on the existing `expiresAt`
     (codes already expire in 15 minutes; TTL just cleans up).
   - `pings/{id}` and `reports/{id}` → now write `expiresAt`
     (created + ~30 days, rules-bounded 7–35 days; re-audit
     pass). TTL policy on `expiresAt` for both. Note: a report
     Gary has not resolved within ~30 days is TTL-deleted —
     resolve or accept that retention.
   - `reserveAttempts/{uid}` → function-written `expiresAt`
     (+48h). TTL policy on `expiresAt`.
2. Firebase console → **Firestore Database → TTL** (or Google Cloud
   console → Firestore → TTL policies) → create one policy per
   collection group on its `expiresAt` field.
3. Wait for policy status **Active** (can take a day). Old docs
   without `expireAt` are never TTL-deleted — Muse runs a one-off
   backfill or manual cleanup for the existing backlog.
4. Verify after a few days: collection counts stop growing linearly;
   notifications and ping cooldown still work (Gary phone test).

## 7. Publish the full rules + emulator test plan (audit C1)

Live Firestore rules are an older variant plus minimal clauses added
piecemeal; the repo `firestore.rules` is **not** proof of what is
live. This is the single biggest unknown. Plan:

1. **Capture live first**: Firebase console → Firestore → Rules →
   copy the deployed rules into a dated backup file (outside the
   repo or in a clearly-named snapshot) before changing anything.
   Diff it against repo `firestore.rules`; list every difference.
2. **Emulator tests before publish** (Muse builds; needs Java +
   Firebase emulator, or CI): use `@firebase/rules-unit-testing`
   against the repo rules, covering at minimum:
   - roles: signed-out / user / agent-pending / agent / admin-email,
     and a fake `role:'admin'` doc that must gain nothing;
   - every order status transition, legal and illegal, per actor
     (buyer / agent / admin / outsider), incl. expiry windows;
   - order-create validation: listing exists/active/owned by agent,
     price matches listing or floating bounds, min/max, fee/total
     arithmetic (audit C2);
   - account listings: reserve only with a real sibling order, seller
     locked while reserved, delete only when active (audit C3);
   - chat: participant-only read/write, `isSystem` cannot be forged,
     `senderName` capped, no extra fields (audit C4);
   - timestamps: `createdAt == request.time` enforced everywhere
     (audit H1);
   - identity: email bound to auth token, reserved display names
     (audit H4); rate-limit counters if added (H3).
3. **Publish the full repo ruleset** in one go (console paste or
   `firebase deploy --only firestore:rules`) at a quiet time, with
   the step-1 backup ready to re-publish as rollback.
4. **Smoke-test immediately** with three accounts (buyer / agent /
   Gary admin): sign-in, listings load, place + confirm + complete a
   small test order, chat all three sides, account listing reserve,
   Telegram + FCM notification. Watch for permission-denied errors —
   a query the new rules can't prove fails closed and visibly.
5. From then on: rules change **only** via repo + tests + full
   publish. No more minimal console clauses — that is how live and
   repo diverged.

## 8. Web headers / CSP (`vercel.json`, audit M4)

`vercel.json` is **headers-only**. It deliberately contains no
`buildCommand`, `outputDirectory`, or `framework` keys, so the Vercel
dashboard settings (framework Other, build command, output
`build/web`) stay exactly as they are. Do not add build keys to it.

Enforcing immediately: `X-Frame-Options: DENY` (+ CSP
`frame-ancestors 'none'`), `X-Content-Type-Options: nosniff`,
`Referrer-Policy: strict-origin-when-cross-origin`,
`Permissions-Policy` (camera/mic/geolocation/payment/etc. off),
`Cross-Origin-Opener-Policy: same-origin-allow-popups` (plain
`same-origin` would break the Google sign-in popup), and HSTS.

**CSP ships as `Content-Security-Policy-Report-Only` first — on
purpose.** A wrong enforcing CSP on a real-money app breaks sign-in,
Firestore, or notifications silently on users' phones, and TrustPay's
arrival paths (in-app WebViews, Custom Tabs, installed PWA) can't be
fully simulated on desktop. Report-only blocks nothing; violations
show in the browser console. Flip to enforcing after this checklist:

1. Deploy with report-only; Gary phone-tests the installed app:
   Google sign-in, Marketplace + rates load, place/confirm/complete a
   test order, chat, account-market images, Profile photo, Connect
   Telegram (t.me opens), FCM + Telegram notification arrival.
2. Muse checks the browser console for CSP violation reports during
   the same flows (desktop + phone-width) and fixes any missing
   origin in `vercel.json`.
3. Rename the header key to `Content-Security-Policy` (value
   unchanged), redeploy, repeat the phone test. If anything breaks,
   revert the key name — one-line rollback.

Why the policy looks the way it does (origins actually used by the
app, checked in `web/index.html`, `lib/`, `web/firebase-messaging-sw.js`):

- `script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' blob:
  https://www.gstatic.com https://accounts.google.com
  https://apis.google.com` — index.html has inline head/body scripts
  (install gate) so `'unsafe-inline'` is required today; Flutter web
  CanvasKit is WebAssembly (`'wasm-unsafe-eval'`) and loads from
  gstatic, as do the Firebase JS SDK and the FCM service worker's
  `importScripts`; Google sign-in uses accounts/apis.google.com.
  Removing `'unsafe-inline'` needs nonce/hash plumbing through the
  Flutter bootstrap — a later hardening project, not a launch blocker.
- `style-src 'self' 'unsafe-inline' https://fonts.googleapis.com` —
  inline gate styles + Flutter-injected styles + Google Fonts CSS.
- `font-src 'self' data: https://fonts.gstatic.com` — Flutter's
  fallback Noto fonts (incl. Myanmar) come from gstatic.
- `connect-src` — Firestore (`firestore.googleapis.com`, https +
  wss), Auth (`identitytoolkit`/`securetoken.googleapis.com`),
  FCM/installations (`fcmregistrations`/`firebaseinstallations.
  googleapis.com`), the Auth handler domain, and live rates from
  `raw.githubusercontent.com`. Nothing else may phone home.
- `img-src 'self' data: blob: https:` — account listings use arbitrary
  seller-supplied https image URLs and profile photos come from
  Google; restricting this breaks the Account Market. The tracking/
  scam-image risk (audit M3) is handled by moderation/reporting, not
  CSP. Tighten if images move to controlled hosting.
- `frame-src` — only the Firebase Auth handler + Google accounts
  (sign-in popup/iframe). `object-src 'none'`, `base-uri 'self'`,
  `form-action 'self'`, `worker-src 'self' blob:` (install + FCM
  service workers), `manifest-src 'self'`.
- Telegram links (`https://t.me/...`) are top-level navigations, not
  subresource loads, so CSP needs no entry for them.
- When App Check/reCAPTCHA lands (§4), add `https://www.google.com`
  to `script-src`/`frame-src`/`connect-src` before enforcing.

## 9. Privacy & retention — decisions Gary must make (audit M8, M2, M3)

Escrow chat contains account credentials by design (handover
checklist), messages are immutable, and admin can read all chats.
Before public launch, Gary decides and Muse implements:

1. **Chat retention**: keep completed-order chats how long? (e.g.
   90 days / 1 year / forever). Shorter = less damage if an account
   leaks; longer = better dispute evidence. Needs a scheduled cleanup
   or TTL field — messages have no `expireAt` today.
2. **Account deletion / data export**: a user asking "delete my data"
   currently has no flow; deleting a user orphans orders/chats.
   Decide: self-serve delete, admin-handled delete, and what happens
   to completed trade records (financial records usually must be kept
   for a period even after account deletion).
3. **Disclosure**: a short privacy notice in English + Myanmar inside
   the app — what is stored (profile, orders, chat, FCM token +
   device user-agent, Telegram link), that admin can read escrow
   chats, retention periods, and how to request deletion. Users
   handing over account credentials deserve to know who can see them.
4. **FCM tokens / Telegram links**: treated as sensitive (push-spam /
   impersonation if leaked); admin-readable by design today — keep
   the admin account locked down (§2) and prune dead tokens (already
   done in functions).
5. **Account-listing images**: arbitrary https URLs track viewers'
   IPs. Decide: keep (with report button + admin queue, audit M3),
   proxy images, or move to controlled upload later (cost decision —
   $0 rule).
6. **Never** ask users for OTPs/passwords outside the handover
   checklist wording already in the app; admin never needs a user's
   OTP (already stated in-app — keep it).

## 10. Dependency upgrade plan (audit M7)

Pinned old because of the build VM's Flutter; Vercel builds clone
Flutter **stable** unpinned, so a Vercel build can silently jump SDKs.

1. **Pin Flutter in `vercel-build.sh`** to the exact version the app
   is tested with (clone `--branch <version>`), so deploys are
   reproducible. Upgrade deliberately, not by accident.
2. Upgrade path, one step at a time with Gary phone-testing after
   each: Flutter SDK → `firebase_core` / `cloud_firestore` /
   `firebase_auth` / `firebase_messaging` / `google_sign_in` to
   current compatible versions → functions `firebase-admin` /
   `firebase-functions` majors → align `web/firebase-messaging-sw.js`
   compat SDK (10.13.2, verified live) with the page SDK only when
   the push path is re-tested end to end.
3. `npm audit` in `functions/` and `flutter pub outdated` on a
   monthly cadence (or CI on push); fix high/critical promptly,
   batch the rest.
4. Every upgrade deploy keeps the by-name functions deploy rule and
   the phone-test rule: sign-in, order flow, notifications.

## 11. Rates source risk + damping guard (audit M5)

Live rates come from a single scraped source (etcurrency USD/MMK
street rate) plus a free cross-rate API, published hourly to the
public `rates` branch, which the app fetches unsigned from
`raw.githubusercontent.com`. If the source is wrong or the GitHub
account/branch is compromised, the rate card and floating prices move.

Mitigations already in place: agent-confirm before buyer pays,
floating bounds + auto-pause on stale/>3% jumps, and Gary's manual
check against real agent quotes.

**Damping guard status:** a 5%-per-hour clamp exists in
`.github/scripts/fetch-rates.py` (repo commit `6444bf0`) — a new
USD buy/sell is clamped to within 5% of the previously published
value, so one noisy scrape can't swing the card. **Confirm it is
pushed and the hourly workflow is running the clamped script before
relying on it**; as of the audit it was recorded as not yet pushed.
A genuine street move larger than 5% then takes a few hours to fully
show — acceptable, and agent-confirm covers the gap.

Later hardening, in order: protect the GitHub account (§2 step 7) and
the `rates` branch; add a second source and publish the median;
sign `rates.json` and verify in-app. None of these block soft launch
while agent-confirm is on.

---

## Incident quick reference

- **Bot sending fake alerts** → §1 revoke immediately in BotFather
  (kills the token in seconds), then rotate properly.
- **Admin account compromise suspected** → Google account recovery +
  sign out all devices (§2), then check Firebase console audit logs,
  rotate bot token, and review recent orders/chats before reopening.
- **Rules publish breaks the app** → re-publish the §7 step-1 backup
  rules; investigate offline with emulator tests.
- **CSP breaks something after enforcing** → rename header back to
  report-only (§8), redeploy, fix origin list.
- **Runaway bill** → Billing console first; quota caps / billing
  disable per §5; check Functions logs for abuse loops.
