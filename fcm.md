# TrustPay — Firebase Cloud Messaging (web push)

Status: **plumbing only, Phase 1.** The service worker
(`web/firebase-messaging-sw.js`) exists with a **placeholder**
firebaseConfig. No real push can be sent or received until Phase 2
wires the real config + VAPID key (see "Phase 2 checklist" below).
No Dart UI code was changed in this round; the Dart services worker
owns the Dart side.

## Files

| File | Purpose |
|---|---|
| `web/firebase-messaging-sw.js` | Background-push service worker (this round). Must stay at the web root — see "Service worker location" below. |
| `lib/services/notification_service.dart` *(Dart worker, not this round)* | Permission request, `getToken`, token storage, `onMessage` foreground handler, `onTokenRefresh`. |
| `lib/screens/escrow_screen.dart` | Bell button (`_notify()`) — currently local-only; the Dart worker wires it to the permission/token flow. |

## 1. Permission flow (design — Dart worker implements)

**When to ask: after sign-in / on first order — NEVER on first load.**
A permission prompt on first load is the classic way to get a permanent
"Block" from users who have not yet seen any value. The trigger points:

1. User signs in (Google sign-in, Phase 1 backend) — ask once, after the
   first successful sign-in, with a short in-app explanation first
   ("Get alerts when your buyer pays / your agent sends").
2. Fallback trigger: the first time the user creates an order or taps the
   bell button in the escrow chat — the bell tap is itself a request for
   notifications, so asking there is natural.
3. Ask at most once per device unless the user taps the bell again
   (a deliberate re-ask is fine; nagging on every visit is not).

**How the token is obtained (Dart, `firebase_messaging` package):**

```dart
// 1. Ask permission (web: shows the browser prompt).
final settings = await FirebaseMessaging.instance.requestPermission(
  alert: true, badge: true, sound: true,
);
if (settings.authorizationStatus != AuthorizationStatus.authorized) {
  // Permission denied — see "If permission is denied" below.
  return;
}

// 2. Get the device token. <<< VAPID KEY GOES HERE (Phase 2) >>>
// The real VAPID key (Firebase console > Project settings > Cloud
// Messaging > Web Push certificates) replaces 'PLACEHOLDER_VAPID_KEY'.
// Without it, getToken() fails on web.
final token = await FirebaseMessaging.instance.getToken(
  vapidKey: 'PLACEHOLDER_VAPID_KEY',
);

// 3. Store it (see "Where the token is stored" below).
await FirebaseFirestore.instance
    .collection('fcmTokens')
    .doc(user.uid)
    .set({'token': token, 'updatedAt': FieldValue.serverTimestamp()});
```

Notes for the Dart worker:
- `getToken()` on web automatically registers
  `/firebase-messaging-sw.js` (the file in this round) — no manual
  service-worker registration is needed. Passing an explicit
  `serviceWorkerRegistration` is optional, not required.
- Foreground messages (app open): `FirebaseMessaging.onMessage.listen(...)`
  — show an in-app banner/snackbar; the service worker does **not** fire
  while the page is in the foreground.
- The VAPID key is a **public** key — it is safe to ship in client code.
  It is NOT a secret. The FCM **server key / service-account key** is the
  secret and must never appear in client code (see §4).

**Where the token is stored — Firestore schema:**

```
fcmTokens/{uid}        (one document per user; one token per user for
                        launch — a user on two devices overwrites with
                        the latest token; multi-device support, if ever
                        needed, is fcmTokens/{uid}/tokens/{token})
  token: string        // FCM registration token for this user's browser
  updatedAt: timestamp // server timestamp, refreshed on every getToken
```

One document per user keeps the Cloud Function lookup trivial
(§4): read `fcmTokens/{recipientUid}` and send to `token`.

**Token refresh handling:**
FCM tokens can change (browser data cleared, token rotated). Handle it
in the Dart service:

```dart
FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
  await FirebaseFirestore.instance
      .collection('fcmTokens')
      .doc(user.uid)
      .set({'token': newToken, 'updatedAt': FieldValue.serverTimestamp()});
});
```

Also re-run `getToken()` + store on every sign-in, so a rotated token is
picked up even if the refresh event was missed while the app was closed.

**If permission is denied:**
- Nothing crashes. `requestPermission()` returns `denied`; the Dart code
  must treat that as a normal outcome, not an error.
- The bell button in `escrow_screen.dart` stays **local-only** exactly as
  it is today (system line + snackbar confirming it was recorded). It
  must not show an error, and tapping it again may re-ask permission —
  on web, a denied permission can only be re-granted by the user in the
  browser's site settings, so the re-ask will silently stay denied;
  the bell should then show a short hint ("Notifications are blocked —
  allow them in your browser's site settings") rather than looping.
- No token is stored for that user, so the Cloud Function (§4) simply
  has nobody to send to — it skips silently.

## 2. What WORKS in this round (after Phase 2 wires the real config)

Once the real `firebaseConfig` (in `web/firebase-messaging-sw.js` and in
the Dart `Firebase.initializeApp` options) and the real VAPID key (in
the Dart `getToken()` call) are in place, all of this works with **no
further code**:

- **Permission prompt** — as designed in §1 (after sign-in / first order).
- **Token storage** — token saved to `fcmTokens/{uid}`.
- **Receiving while the app is open** — `onMessage` foreground handler
  (Dart worker) shows an in-app alert.
- **Receiving in background / app closed** — this service worker shows
  the notification; tapping it focuses/opens the app (§"Service worker").
- **Manual test push from the Firebase console** — exact steps:
  1. Firebase console → select the TrustPay project → left menu
     **Engagement → Messaging** (Cloud Messaging).
  2. Click **"Send your first message"** (later: **Create campaign →
     Firebase Notification messages**).
  3. Fill **Notification title** (e.g. `TrustPay test`) and
     **Notification text** (e.g. `Buyer paid — please send USD`).
  4. Click **"Send test message"** → paste the FCM token from
     `fcmTokens/{uid}` in Firestore (or from the browser console where
     the Dart code logged it) → click **Test**.
  5. The notification appears on the device even if the TrustPay tab is
     closed (browser open). If the app is open, it arrives via
     `onMessage` instead — test both states.

## 3. Service worker location & the index.html question

- `web/firebase-messaging-sw.js` is in the right place. `flutter build
  web` copies `web/` to the build output root, so the file is served at
  `/firebase-messaging-sw.js` — exactly where Firebase expects it.
  **Do not move it into a subfolder and do not rename it.**
- **No change to `web/index.html` is required.** Firebase's web SDK
  auto-registers `/firebase-messaging-sw.js` when `getToken()` is called
  without an explicit registration. Flutter's own
  `flutter_service_worker.js` (registered by `flutter_bootstrap.js`)
  is a separate registration that only caches the app; the two coexist.
- One caveat for later: the service worker must be served from the
  **domain root**. Vercel serves TrustPay at the root today, so this
  holds. If the app were ever served under a sub-path (e.g.
  `example.com/trustpay/`), the file would still have to live at the
  domain root — flag it then, don't "fix" it now.
- The notification icon is `/icons/Icon-192.png` — verified present in
  `web/icons/` on 2026-12-06 (alongside `Icon-512.png` and the maskable
  variants).

## 4. What does NOT work yet — automated sending needs Cloud Functions

Nothing in this round sends a push automatically. The events that need
alerts — **buyer paid → notify agent; merchant sent → notify buyer;
escrow released / money returned → notify both; dispute opened** — all
require a trusted server to notice the event and send the message.
That server is **Cloud Functions (Firebase)**. It is not built in this
round. The project moved to the Blaze plan (monaddailynews) on
2026-12-06, so Cloud Functions can now be deployed — the remaining
step is building them, not the plan.

**The Functions path (precise, for the later build):**
- Triggers (Firestore):
  - `onCreate` on `orders/{orderId}` — a new order exists →
    notify the **agent** (and Admin Gary) that a buyer wants to trade.
  - `onUpdate` on `orders/{orderId}` where `status` changes to
    `paid` → notify the **agent** ("buyer paid — send USD / deliver
    the account"); where `status` changes to `sent` → notify the
    **buyer** ("agent sent — please confirm receipt"); where `status`
    changes to `released` / `refunded` → notify **both** parties.
  - `onCreate` on `chats/{orderId}/messages` — a new chat message →
    notify the other participants (buyer ↔ agent ↔ Admin Gary) who are
    not the sender. (Exact collection names to be confirmed against the
    Phase 1 Firestore schema — the pattern is the same regardless.)
- Each trigger: read the recipient's UID from the order/chat document,
  look up `fcmTokens/{recipientUid}`, and send with the **Admin SDK**
  (`admin.messaging().send({ token, notification: { title, body },
  data: { url: '/#/escrow' } })`).
- **The project is already on Blaze (pay-as-you-go)** —
  monaddailynews, since 2026-12-06, so Cloud Functions can be
  deployed. Blaze keeps the same free quotas (2M function
  invocations/month free, FCM itself free with no cap) and only
  bills above them — at TrustPay's launch volume the expected
  bill is $0. Building the Functions is the remaining step, not
  the plan.
- **NEVER embed any FCM server key in client code.** The legacy FCM
  server key and the service-account key are server-side secrets. They
  live only in the Cloud Function environment (or, for the §5
  alternative, in GitHub Secrets). Anyone with the server key can send
  push to every TrustPay user. The client (Flutter app + this service
  worker) needs only the public `firebaseConfig` and the public VAPID
  key.

## 5. GitHub-Action sender alternative — evaluated, NOT built

The idea: a GitHub Actions workflow that sends FCM using the Admin SDK
(or the HTTP v1 API) with a service-account key stored in **GitHub
Secrets** (never in the repo), triggered on a schedule (`cron`) or
manually (`workflow_dispatch`).

**Verdict: NOT viable for real-time trade alerts. Viable only as a
manual stopgap for test/broadcast messages — and even that is barely
worth building.**

Why:
- **A scheduled sender is too slow for real-time.** The fastest GitHub
  Actions schedule is every 5 minutes, and in practice runs are often
  delayed beyond that. A "buyer paid" alert that arrives 5–15 minutes
  late stalls the trade exactly the way push is meant to prevent.
  (TrustPay's hourly rates job already shows GitHub's scheduled cron
  missing runs entirely — see the rates-cron history.) Real-time needs
  an event trigger, not a poll.
- **An event-triggered sender needs a webhook, which GitHub Actions
  does not provide for free.** The only way to trigger a workflow "when
  an order changes" is `repository_dispatch` / `workflow_dispatch` from
  something that notices the change — and that something is itself a
  server (a Cloud Function, or a always-on service). If you have a
  server that can call the webhook, you already have the thing that
  could just send the FCM message directly. The Action adds a hop and
  a failure mode without removing the need for a server.
- **It would still need a secret.** A service-account JSON in GitHub
  Secrets is workable (never in the repo, rotate if leaked), but it is
  the same secret-management burden as Functions, with worse latency.
- The one thing it *can* do: a manually triggered workflow
  (`workflow_dispatch`) that sends a test or broadcast message to a
  token pasted in as an input. That is a debugging convenience, not a
  product feature — and the Firebase console's "Send test message"
  (§2) already does exactly that with no code at all.

**Bottom line:** do not build the GitHub-Action sender as the alert
path. Automated trade alerts need Cloud Functions. The project is
already on Blaze (monaddailynews), so the plan blocker is gone —
the honest interim state is: manual test pushes from the Firebase
console only, and the bell button stays local-only until Functions
are built.

## 6. iPhone caveats (from notifications-plan.md — restated briefly)

- iOS web push works **only on iOS 16.4+**, **only after the user adds
  TrustPay to the Home Screen** (Share → Add to Home Screen) and opens
  it from the Home Screen icon, and **only after they tap Allow**.
- `web/manifest.json` already has `"display": "standalone"`, which is
  the manifest setting iOS requires — that part is done.
- In practice most iPhone users will skip the Home Screen step and get
  no push at all. That is why the rollout is PWA first (Android push
  works well), Android APK second, iPhone native app last. The PWA
  must not be presented to iPhone users as if push "just works" —
  the app should show iPhone users a short "Add to Home Screen" guide
  before asking permission.
- Android PWA push works without install (browser permission only),
  which is why Android is the reliable launch platform for alerts.

## Phase 2 checklist (for the coordinator — real config arrives here)

1. Create the Firebase project; copy the web `firebaseConfig` into
   `web/firebase-messaging-sw.js` (replace the PLACEHOLDER block) and
   into the Dart `Firebase.initializeApp` options.
2. Firebase console → Project settings → Cloud Messaging → Web Push
   certificates → generate/copy the **VAPID key** → put it in the Dart
   `getToken(vapidKey: ...)` call (marked in §1). It is public, not a
   secret.
3. Dart worker: add `firebase_messaging` (and `firebase_core`,
   `cloud_firestore` if not already present), implement §1, wire the
   bell button in `escrow_screen.dart`.
4. Rebuild, deploy to Vercel, verify: token appears in
   `fcmTokens/{uid}`; send a test message from the console (§2, step 4)
   with the tab closed (background → service worker notification) and
   with the tab open (foreground → `onMessage`).
5. Later, separate step: Cloud Functions for automated trade
   alerts (§4). The project is already on Blaze (monaddailynews),
   so no plan approval is needed — building the Functions is
   still a separate decision for Gary.
