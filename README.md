# TrustPay — P2P Escrow Marketplace

P2P escrow / middleman platform (like Binance P2P, but with human merchants)
for money transfer, game account trading, and monetized account trading.

**Demo build — mock data only.** No real backend, no real payments, no real
KPay numbers. All merchants, listings, orders and chat messages are local
sample data in `lib/data.dart`, so the full flow can be tested end to end.

## How it works (demo flow)

1. **Home** — Ads card (business ad only, no rate inside), a separate
   Exchange Rate card (Buy 4500 / Sell 4480 MMK per USD), 3 category cards,
   and 3 Boosted Merchants.
2. **Marketplace** — tabs for the 3 markets, filter chips, boosted listing
   on top, listing cards with Trust Verified badge.
3. **Orders (Chat & Escrow)** — chat with merchant Ko Aung, escrow order
   card: USD 100 = 450,000 MMK + 1% fee 4,500 = **454,500 MMK** to KPay.
   "Pay to Escrow" is simulated locally and advances the 5-step timeline.
4. **Profile** — stats, menu (My Orders, Boost My Listing, Wallet),
   order history with Active / Completed tabs and status badges.

## Tech

- **Flutter, one codebase** — Web PWA now; the same code builds Android
  and iOS later with no rewrite. No third-party packages (Flutter SDK only).
- Language toggle **EN / မြန်မာ** in the header (`lib/l10n.dart`).
- Design: white + blue base, Buy green, Sell red, Boost gold, Online green.
  Small cards, compact text.

## Run

```bash
flutter pub get
flutter run -d chrome        # dev, with hot reload
```

> Note: on this dev VM, Dart's HTTP client stalls through the egress proxy,
> so online `flutter pub get` hangs. Use `dart pub get --offline` instead
> (the pub cache already holds all 26 dependencies) and pass `--no-pub` to
> `flutter analyze` / `flutter test` / `flutter build web`. On a normal
> machine, plain `flutter pub get` works fine.

## Build the Web PWA

```bash
flutter build web            # output in build/web/
```

Serve `build/web/` with any static host. `web/manifest.json` + icons make
it installable as a PWA.

## Build mobile later (same code, no rewrite)

```bash
flutter build apk            # Android
flutter build ios            # iOS (needs a Mac / Xcode)
```

## What is NOT done yet (needs real decisions / accounts)

- Real backend (auth, chat, orders, escrow state) — currently local mock data.
- Real payments / KPay integration — no real money moves in this build.
- Push notifications (FCM) — needs a Firebase project.
- Real merchants, real rates, boost pricing, domain + hosting.
- Play Store / App Store accounts ($25 one-time for Play Store).
