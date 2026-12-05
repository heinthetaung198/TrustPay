# TrustPay notifications — PWA vs APK vs native app

Prepared 2026-12-03 evening (Asia/Bangkok) for Gary's question:
are Web/PWA notifications good enough, given notifications are important?

## Short answer

**PWA is good enough to launch and test. It is NOT good enough as the
final answer** — because on iPhone, a user only gets push if they add
TrustPay to their Home Screen first and then tap Allow. Many iPhone
users will never do that step, so they would miss escrow alerts.
On Android, PWA push works well.

**Recommended order (no rewrite — same Flutter code throughout):**
1. Launch the Web PWA now, add web push (free, via Firebase).
2. When users grow, build the Android APK from the same code —
   direct download first, Play Store later — for reliable push.
3. iPhone native app last (needs Apple Developer account + Mac/Xcode).

## What TrustPay needs notifications for

- Buyer paid → merchant must send USD / deliver the account
- Merchant sent → buyer must confirm receipt
- Escrow released / money returned
- Dispute opened, boost about to expire

These are time-sensitive: a missed alert can stall a trade for hours.

## Comparison

|  | PWA — Android | PWA — iPhone | Flutter APK (Android) | Flutter iOS app |
|---|---|---|---|---|
| Push works? | Yes, well | Yes, ONLY if installed to Home Screen + iOS 16.4 or later | Yes, reliable via FCM | Yes, reliable via APNs/FCM |
| What the user must do | Tap Install / Allow | Share → Add to Home Screen → open from icon → Allow | Download APK, allow "unknown source", Allow | Install from App Store, Allow |
| Needs store / review? | No | No | No (direct download); Play Store later | Yes, App Store review |
| Cost to Gary | Free (Firebase FCM is free) | Free | Free direct; Play Store $25 one-time | Apple Developer account (paid yearly) |
| Weak point | Browser permission prompts get ignored | The Home Screen step — most users skip it | "Unknown source" warning scares some users | Slowest to ship |

Sources checked 2026-12-03: iOS web push needs iOS 16.4+, Home Screen
install, `display: standalone` in the manifest, and a tap to allow
(https://www.mobiloud.com/blog/pwa-push-notifications/,
https://documentation.onesignal.com/docs/en/web-push-for-ios);
Android PWA push works via the Push API/service worker without install,
native push via FCM/APNs is the reliable standard
(https://www.flywheel.so/post/can-pwas-send-push-notifications,
https://instantpwa.com/pwa-vs-native-app/push-notifications);
Flutter + FCM setup is one Firebase project + firebase_messaging
(https://firebase.google.com/codelabs/firebase-fcm-flutter).

## What is already ready in the TrustPay build

- `web/manifest.json` has `"display": "standalone"` — this is exactly
  what iPhone push needs. Good.
- GitHub Pages (the planned host) serves over HTTPS, which push needs.
- `flutter_service_worker.js` exists, but it only caches the app —
  it does NOT handle push subscriptions yet.

## What is NOT ready yet (all normal for a demo build)

- No Firebase project, no FCM — nothing can send a push yet.
- No backend — the app is demo/mock data only, so there is no server
  to know "buyer paid" and send the alert.
- No `android/` or `ios/` folders in `~/workspace/trustpay/` — the
  project was scaffolded web-only. Adding them later is
  `flutter create . --platforms android,ios`, not a rewrite; the Dart
  screens stay the same.

## Decision Gary needs to make (after the push, not now)

Confirm the order above, or say "APK sooner" if most of his first
users are on Android and he wants the most reliable alerts from day 1.
Either way, nothing about the PWA launch changes: the PWA goes live
first so merchants and buyers can test the escrow flow.

## Next build steps, in order

1. Push to GitHub + GitHub Pages live link (waiting on Gary's repo link).
2. Create a free Firebase project, add FCM for web push, add an
   in-app "Add to Home Screen" guide for iPhone users.
3. Later: add Android folder, build APK, test FCM on a real phone.
