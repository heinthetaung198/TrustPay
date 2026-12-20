# TrustPay — P2P Escrow Marketplace

P2P escrow / middleman platform (like Binance P2P, but with human
merchants) for money transfer, game-account trading and
monetized-account trading. Gary is the central escrow holder: the
buyer sends the amount plus a 1% fee to Gary's KPay, Gary confirms
to the merchant, the merchant delivers the foreign currency (how and
where is the merchant's own business), then Gary pays the merchant
via KPay. Revenue is the 1% escrow fee plus paid merchant Boost.

**Live app:** https://trustpay-ashen.vercel.app (Flutter Web PWA,
install is mandatory; English / မြန်မာ switchable). This is a real
backend, not a demo: real Google sign-in, real Firestore data, real
orders and chat. Money itself still moves by hand through KPay —
there is no payment-gateway integration.

## Architecture

| Piece | What | Where |
|---|---|---|
| Client | Flutter Web PWA (same code to Android/iOS later), 4 tabs: Home, Marketplace (ငွေလွှဲ / Monetization / Game Account), Orders, Profile | `lib/`, hosted on Vercel |
| Auth | Firebase Auth, Google sign-in only | Firebase project `monaddailynews` (Blaze) |
| Database | Cloud Firestore, asia-southeast1. Collections: `users`, `listings`, `accountListings`, `orders`, `chats/{orderId}/messages`, `pings`, `reports`, `orderFlags`, `agentApplications`, `fcmTokens`, `telegramLinks`, `telegramLinkCodes`, plus function-only `notificationEvents`, `reserveAttempts` | `firestore.rules`, `backend-schema.md` |
| Functions | Cloud Functions v2, Node 22, asia-southeast1, `maxInstances: 3`: `notifyNewOrder`, `notifyNewMessage`, `notifyOrderStatus`, `notifyPing`, `telegramWebhook`, `reserveAccountOrder` | `functions/` |
| Notifications | FCM web push **and** Telegram bot (`@trustpay_noti_bot`) in parallel; Telegram is primary because PWA push is unreliable app-closed/screen-off on some Android phones | `functions/index.js`, `fcm.md` |
| Rates | Live street rates USD/THB/KRW/MYR/SGD → MMK, fetched hourly by GitHub Actions into `rates.json` on the `rates` branch (never `main`, so rates never rebuild production) | `.github/workflows/rates.yml` |

Key flows: one two-way listing per agent+currency (Fixed price, or
Floating margin vs the reference rate); an order starts
`pending_agent`, the agent confirms/rejects, then role step buttons
drive it — buyer "I have paid" → admin "Payment received" →
agent/seller "Sent"/"Account handed over" → buyer "Received".
Countdown/auto-cancel applies only before payment (money 30 min,
account 2 h). Account-market buys go through the
`reserveAccountOrder` function only — clients cannot create account
orders or reserve listings directly (rules-enforced).

`trustpay-7a6e2` is a retired backup Firebase project — do not
delete it, do not deploy to it. Agent approval is in-app only
(Dashboard → Admin Panel), never via the Firebase console.

## Deploy order — critical, do not reorder

Full detail and rollback in `SECURITY.md` ("Deploy order"). Short
version, quiet time, all steps back-to-back, Gary's phone ready:

1. **Indexes first (any time before):**
   `firebase deploy --only firestore:indexes --project monaddailynews`
   Wait until every index shows **Enabled** in the console. Note:
   an indexes deploy syncs the console to `firestore.indexes.json`
   — composite indexes that exist only in the console and not in
   that file can be deleted by the deploy, so check the console
   list first. (The old unused `listings(currency, active,
   createdAt)` console index is expected to disappear; nothing
   queries it.)
2. **Functions second, by name only** (never a blanket deploy —
   five pre-existing us-central1 v1 functions in this project must
   not be touched):
   `cd functions && npm run deploy`
   (expands to the six named functions; confirm all six ACTIVE,
   asia-southeast1, Node 22).
3. **Rules third:**
   `firebase deploy --only firestore:rules --project monaddailynews`
   Back up the currently deployed rules first (`SECURITY.md` §7).
   From this moment an old client may break on changed write
   shapes — that is why step 4 follows immediately. Do **not** run
   a bare `firebase deploy --only firestore` casually: it publishes
   rules + indexes together, outside this order.
4. **Client last:** push to GitHub `main` (via the GitHub connector
   snapshot push — never `git push` from the VM); Vercel builds and
   deploys production. Then Gary phone-tests the changed flow
   before it counts as done.

Secrets (Telegram bot token, webhook secret) live in Secret
Manager only — never in this repo, never in chat.

## Firestore indexes

`firestore.indexes.json` holds every composite index the code
actually queries (audited against `lib/` + `functions/`):

| Collection | Fields | Query |
|---|---|---|
| `orders` | `buyerId` ASC, `createdAt` DESC | buyer's orders, newest first |
| `orders` | `agentId` ASC, `createdAt` DESC | agent's incoming orders |
| `agentApplications` | `status` ASC, `createdAt` DESC | admin pending queue |
| `notificationEvents` | `senderId`, `type`, `orderId` ASC, `createdAt` DESC | ping-cooldown latest-claim lookup in `notifyPing` |

Everything else deliberately needs **no** composite index —
single-equality or equality-merge queries served by automatic
single-field indexes, sorted in memory where needed: `listings`
(`active`, `agentId`), `accountListings` (`status`, `sellerId`),
`pings` (`orderId`), `users` (`role`), `chats/.../messages`
(`createdAt` order only), admin `reports`/`orderFlags` (unfiltered),
the reserve open-order cap (`buyerId` + `type` + `status in …`,
equality/`in` merge), and the notification rate-limit count
(`senderId` + `type` + `hourBucket`, equality only). If you add an
equality + `orderBy` query on a different field, add its index here
in the same change.

## Ops

- **Security / launch checklist:** `SECURITY.md` — read before any
  public launch. Verdict at last audit: soft launch with known
  merchants only, Gary manually verifies every order total.
- **Schema:** `backend-schema.md`. **Rules tests:** `rules-tests/`
  (`node rules-tests/sanity-check.mjs` offline;
  `cd rules-tests && npm install && npm test` needs Java + the
  Firestore emulator).
- **Backup / restore:** `docs/backup-runbook.md` +
  `scripts/backup-firestore.sh` (weekly export; bucket is a
  placeholder until Gary/Muse creates it — nothing is scheduled
  yet).
- **Monitoring / alerts:** `docs/monitoring.md` (function-error,
  budget and uptime alerts; console steps, $0-tier notes).
- **CI:** `docs/ci-workflow.yml` — the workflow content; it is
  **not** active until Gary pastes it into
  `.github/workflows/ci.yml` on GitHub (see the header comment in
  that file for the exact paste steps).
- **Consoles:** Firebase
  https://console.firebase.google.com/project/monaddailynews ·
  Google Cloud https://console.cloud.google.com/home/dashboard?project=monaddailynews ·
  Vercel https://vercel.com/dashboard · GitHub
  https://github.com/heinthetaung198/TrustPay
- **Budget:** ฿150/month alerts-only budget alert exists; alerts
  email, they do not cap spend (`SECURITY.md` §5). Cost rule: pay
  absolutely nothing up to ~1,000 users — every new service must
  fit a free tier or be Gary's explicit decision.

## Develop

```bash
flutter pub get
flutter run -d chrome        # dev, with hot reload
flutter analyze && flutter test
cd functions && npm test     # node --test, no deps needed
node rules-tests/sanity-check.mjs
```

> On the Muse dev VM, Dart's HTTP client stalls through the egress
> proxy, so online `flutter pub get` hangs: use
> `dart pub get --offline` and pass `--no-pub` to
> `flutter analyze` / `flutter test` / `flutter build web`. On a
> normal machine plain `flutter pub get` works.
>
> `functions/package-lock.json` does not exist yet: generating it
> needs the npm registry, and the VM's offline npm cache does not
> hold `firebase-admin`/`firebase-functions`
> (`npm install --package-lock-only --offline` →
> `ENOTCACHED`). First machine with registry access should run
> `cd functions && npm install --package-lock-only` and commit the
> lockfile; until then function deploys resolve `^12.0.0`/`^5.0.0`
> fresh each time.

## Build

```bash
flutter build web            # output in build/web/ (Vercel does this)
flutter build apk            # Android, later
flutter build ios            # iOS, later (needs a Mac / Xcode)
```
